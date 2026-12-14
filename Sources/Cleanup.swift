import Foundation

extension Library {
    static let stale = CleanError("The selection or its protection changed. Scan again and review the files.")

    func trash(_ indices: [Int], move: (SafeFile) throws -> Void = { try $0.moveToTrash() }) throws -> Int {
        guard !indices.isEmpty, Set(indices).count == indices.count, indices.allSatisfy(items.indices.contains) else { throw Self.stale }
        let selected = indices.map { items[$0] }
        let scopes = Set(selected.map { ["project","backup"].contains($0.kind) ? $0.kind : "codex" })
        guard scopes.count == 1, selected.allSatisfy({ block($0).isEmpty }) else { throw Self.stale }
        let keepSnapshot = SafeFile(keepFile)
        let fresh = try Library(root: root, home: home, projects: scopes.contains("project"))
        var allowed = [String: Item]()
        for item in fresh.items where fresh.block(item).isEmpty { allowed[item.file.url.path] = item }
        guard selected.allSatisfy({ allowed[$0.file.url.path] == $0 }) else { throw Self.stale }
        var moved = 0
        for item in selected {
            guard keepSnapshot == SafeFile(keepFile) else { break }
            do { try move(item.file); moved += 1 }
            catch { continue }
        }
        return moved
    }

    func deleteChats(_ ids: [String], using cli: CodexLogin, progress: (Int) -> Void) throws -> Int {
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw Self.stale }
        for id in ids {
            guard let chat = chats[id], chat.indexed, chat.blocked.isEmpty else { throw Self.stale }
        }
        let logs = Dictionary(grouping: items.filter { $0.kind == "history" }, by: \.owner)
        var accepted = [Chat]()
        for (offset, id) in ids.enumerated() {
            progress(offset + 1)
            // A long batch can outlive its first scan. Recheck the entire group just before deletion.
            let fresh = try autoreleasepool { try Library(root: root, home: home) }
            guard let chat = chats[id], fresh.chats[id] == chat,
                  logs[id, default: []].allSatisfy({ SafeFile($0.file.url) == $0.file }) else { continue }
            var complete = true
            for target in chat.deleteRoots.subtracting([id]).sorted() + [id] {
                if try !cli.deleteChat(target, root: root) { complete = false; break }
            }
            if complete { accepted.append(chat) }
        }
        let remaining = try Library(root: root, home: home)
        let members = Set(remaining.chats.values.flatMap(\.members))
        return accepted.filter { $0.members.isDisjoint(with: members) }.count
    }

    func payload() -> [String: Any] {
        let chatList: [[String: Any]] = chats.values.map { chat in
            ["id": chat.id, "title": chat.title.isEmpty ? "Chat · " + chat.id.suffix(8) : chat.title,
             "folder": chat.folder, "updated": chat.updated, "archived": chat.archived,
             "blocked": chat.blocked, "indexed": chat.indexed, "kept": chat.kept, "members": chat.members.count]
        }
        let files: [[String: Any]] = items.enumerated().map { index, item in
            ["id": index, "name": item.file.url.lastPathComponent, "path": item.file.url.path, "kind": item.kind,
             "owner": item.owner, "project": item.project, "blocked": block(item),
             "size": item.file.size, "updated": Int64(item.file.modified.timeIntervalSince1970)]
        }
        return ["chats": chatList, "files": files, "home": home.path, "root": root.path, "projects": projectsScanned,
                "dbSize": databases.compactMap { SafeFile($0)?.size }.reduce(0,+),
                "dbNames": databases.map(\.lastPathComponent), "warnings": warnings]
    }
}
