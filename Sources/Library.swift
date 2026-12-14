import Foundation
import Darwin

struct Chat: Equatable {
    let id: String
    var title: String
    var folder: String
    var updated: Int64
    var archived: Bool
    var indexed: Bool
    var pinned = false
    var active = false
    var kept = false
    var members = Set<String>()
    var projects = Set<String>()
    var deleteRoots = Set<String>()

    var blocked: String { kept ? "Kept" : pinned ? "Pinned" : active ? "Recent" : "" }
}

struct Item: Equatable {
    let file: SafeFile
    let kind: String
    let owner: String
    let project: String
    let recent: Bool
}

private let uuidPattern = try! NSRegularExpression(pattern: "[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")

func rolloutID(_ name: String) -> String? {
    guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"),
          let match = uuidPattern.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
          let range = Range(match.range, in: name) else { return nil }
    return String(name[range])
}

func writerBusy(_ lock: URL) -> Bool {
    let fd = open(lock.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard fd >= 0 else { return errno != ENOENT }
    defer { close(fd) }
    return flock(fd, LOCK_SH | LOCK_NB) != 0
}

private func validDirectory(_ url: URL) -> Bool {
    var info = stat()
    return fstatat(AT_FDCWD, url.path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0 && info.st_mode & S_IFMT == S_IFDIR
}

struct Library {
    let root: URL
    let home: URL
    let projectsScanned: Bool
    let threads: [String: ThreadInfo]
    var chats = [String: Chat]()
    var items = [Item]()
    var warnings = [String]()
    var databases = [URL]()
    private var keptIDs = Set<String>()
    private var protectedFolders = Set<String>()
    private var store: URL { root.appendingPathComponent("cleanpro") }
    var keepFile: URL { store.appendingPathComponent("kept.json") }
    var backupFolder: URL { store.appendingPathComponent("backups") }
    static let currentHome = FileManager.default.homeDirectoryForCurrentUser
    static let codex = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
        ?? currentHome.appendingPathComponent(".codex")

    init(root: URL = codex, home: URL = currentHome, projects: Bool = false) throws {
        self.root = root
        self.home = home
        projectsScanned = projects
        guard validDirectory(root) else { throw CleanError("Cannot access the local Codex folder. Check its location and permissions.") }
        let manager = FileManager.default
        threads = try threadIndex(at: root)
        databases = try databaseFiles(in: root).filter { SafeFile($0) != nil }
        let hasState = databases.contains { $0.lastPathComponent.hasPrefix("state_") }
        let cutoff = Int64(Date().timeIntervalSince1970) - 900
        var roots = [String: String]()
        for (id, thread) in threads {
            var top = id
            var seen = Set<String>()
            while let parent = threads[top]?.parent, !parent.isEmpty, UUID(uuidString: parent) != nil {
                guard seen.insert(top).inserted else { throw CleanError("A cycle in the Codex chat index prevented a safe scan.") }
                top = parent
            }
            roots[id] = top
            let info = threads[top] ?? ThreadInfo()
            var chat = chats[top] ?? Chat(id: top, title: info.title, folder: info.folder, updated: 0,
                                         archived: info.archived, indexed: hasState && threads[top] != nil)
            chat.members.insert(id)
            // Codex cascades to spawned agents, but side chats need their own delete command.
            if !thread.spawned { chat.deleteRoots.insert(id) }
            if !thread.rollout.isEmpty {
                let path = URL(fileURLWithPath: thread.rollout)
                let inside = ["sessions","archived_sessions"].contains { path.path.hasPrefix(root.path + "/" + $0 + "/") }
                if !inside || path.standardized.path != thread.rollout || rolloutID(path.lastPathComponent) != id {
                    chat.indexed = false
                }
            }
            chat.updated = max(chat.updated, thread.updated)
            chat.pinned = chat.pinned || thread.pinned
            chat.active = chat.active || thread.updated >= cutoff || writerBusy(root.appendingPathComponent("thread-writer-locks/\(id).lock"))
            if !thread.folder.isEmpty { chat.projects.insert(thread.folder) }
            chats[top] = chat
        }

        func collect(_ folder: URL, kind: String, project: String = "") {
            guard validDirectory(folder) else { return }
            var missed = false
            let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in missed = true; return true })
            defer { if missed || enumerator == nil { warnings.append("Some files could not be read in \(folder.path).") } }
            while let url = enumerator?.nextObject() as? URL {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true || ["node_modules", "__pycache__", "venv"].contains(url.lastPathComponent) {
                    enumerator?.skipDescendants()
                    continue
                }
                guard values?.isDirectory != true, let file = SafeFile(url) else { continue }
                let parts = url.pathComponents.dropFirst(folder.pathComponents.count)
                var owner = ""
                if kind == "history" {
                    guard let id = rolloutID(url.lastPathComponent) else { continue }
                    owner = roots[id] ?? id
                    if chats[owner] == nil {
                        chats[owner] = Chat(id: owner, title: "", folder: "", updated: 0, archived: folder.lastPathComponent == "archived_sessions", indexed: false,
                                            active: writerBusy(root.appendingPathComponent("thread-writer-locks/\(id).lock")))
                    }
                    chats[owner]?.members.insert(id)
                    roots[id] = owner
                } else if kind == "generated" || kind == "attachment" {
                    guard let id = parts.dropLast().first(where: { UUID(uuidString: $0) != nil }) else { continue }
                    owner = roots[id] ?? id
                } else if kind == "backup" {
                    guard parts.count == 2, let group = parts.first, group.hasPrefix("CleanPro Backup "),
                          UUID(uuidString: String(group.dropFirst("CleanPro Backup ".count))) != nil,
                          url.lastPathComponent.range(of: "^(state|thread_history|turn_metadata)_[0-9]+[.]sqlite$", options: .regularExpression) != nil else { continue }
                }
                let modified = Int64(file.modified.timeIntervalSince1970)
                if var chat = chats[owner] {
                    chat.updated = max(modified, chat.updated)
                    chat.active = chat.active || modified >= cutoff
                    chats[owner] = chat
                }
                items.append(Item(file: file, kind: kind, owner: owner, project: project, recent: kind != "backup" && modified >= cutoff))
            }
        }

        for (name, kind) in [("sessions", "history"), ("archived_sessions", "history"), ("attachments", "attachment"),
                             ("generated_images", "generated"), ("visualizations", "generated")] {
            collect(root.appendingPathComponent(name), kind: kind)
        }
        collect(backupFolder, kind: "backup")
        if projects {
            var scanned = Set<String>()
            for path in Set(threads.values.map(\.folder)).sorted(by: { $0.count < $1.count }) {
                guard path.hasPrefix(home.path + "/"), !path.contains("\0") else { continue }
                let project = URL(fileURLWithPath: path, isDirectory: true).standardized
                let relative = project.pathComponents.dropFirst(home.pathComponents.count)
                guard project.path == path, !relative.isEmpty, relative.first != "Library",
                      !relative.contains(where: { $0.hasPrefix(".") }), validDirectory(project) else { continue }
                for name in ["output", "outputs"] {
                    let folder = project.appendingPathComponent(name, isDirectory: true)
                    guard !scanned.contains(where: { folder.path.hasPrefix($0 + "/") }), validDirectory(folder) else { continue }
                    scanned.insert(folder.path)
                    collect(folder, kind: "project", project: path)
                }
            }
        }
        try reloadKept()
    }

    private mutating func reloadKept() throws {
        keptIDs.removeAll()
        if FileManager.default.fileExists(atPath: keepFile.path) {
            guard SafeFile(keepFile) != nil else { throw CleanError("CleanPro cannot safely read your Keep list.") }
            keptIDs = try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: keepFile))
        }
        protectedFolders.removeAll()
        for (id, var chat) in chats {
            chat.kept = keptIDs.contains(id) || !chat.members.isDisjoint(with: keptIDs)
            chats[id] = chat
            if chat.kept || chat.pinned { protectedFolders.formUnion(chat.projects) }
        }
    }

    func prepareStore(backups: Bool = false) throws {
        for dir in backups ? [store, backupFolder] : [store] {
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            guard validDirectory(dir) else { throw CleanError("CleanPro’s data folder must be a local directory.") }
        }
    }

    mutating func keep(_ id: String, enabled: Bool) throws {
        guard let chat = chats[id] else { throw CleanError("Scan again to update this chat.") }
        try prepareStore()
        try reloadKept()
        var ids = keptIDs
        let group = chat.members.union([id])
        if enabled { ids.formUnion(group) } else { ids.subtract(group) }
        try JSONEncoder().encode(ids.sorted()).write(to: keepFile, options: .atomic)
        try reloadKept()
    }

    func block(_ item: Item) -> String {
        if let chat = chats[item.owner] { return chat.blocked }
        if keptIDs.contains(item.owner) { return "Kept" }
        if item.kind == "project", protectedFolders.contains(where: {
            item.project.caseInsensitiveCompare($0) == .orderedSame ||
                item.file.url.path.lowercased().hasPrefix($0.lowercased() + "/output/") ||
                item.file.url.path.lowercased().hasPrefix($0.lowercased() + "/outputs/")
        }) { return "Kept project" }
        return item.recent ? "Recent" : ""
    }
}
