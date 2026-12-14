import Darwin
import Foundation
import SQLite3

func runLibraryTests() throws {
    let manager = FileManager.default
    let home = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    let root = home.appendingPathComponent(".codex")
    let project = home.appendingPathComponent("Work")
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: home) }

    let parent = UUID().uuidString, child = UUID().uuidString, other = UUID().uuidString
    let archived = UUID().uuidString, unlinked = UUID().uuidString
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    precondition(sqlite3_open(root.appendingPathComponent("state_5.sqlite").path, &db) == SQLITE_OK)
    let schema = """
        CREATE TABLE threads (id TEXT, title TEXT, cwd TEXT, updated_at INT);
        INSERT INTO threads VALUES ('\(parent)', 'Parent', '\(project.path)', 1),
            ('\(child)', 'Agent', '\(project.path)', 1), ('\(other)', 'Other', '\(project.path)', 1);
        CREATE TABLE thread_spawn_edges (parent_thread_id TEXT, child_thread_id TEXT);
        INSERT INTO thread_spawn_edges VALUES ('\(parent)', '\(child)');
        """
    precondition(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)

    func write(_ relative: String, recent: Bool = false) throws {
        let url = home.appendingPathComponent(relative)
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: url)
        if !recent {
            try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: url.path)
        }
    }
    try write(".codex/sessions/2026/01/01/rollout-date-\(parent).jsonl.zst")
    try write(".codex/sessions/rollout-date-\(child)-\(UUID().uuidString).jsonl")
    try write(".codex/sessions/rollout-date-\(other).jsonl", recent: true)
    try write(".codex/archived_sessions/rollout-date-\(archived).jsonl.zst")
    try write(".codex/generated_images/\(child)/image.png")
    try write(".codex/attachments/\(unlinked)/note.txt")
    try write("Work/output/report.pdf")
    try write("Work/outputs/subfolder/chart.png")
    for path in ["Work/source.txt", "Work/output/node_modules/code.js", "Work/outputs/.hidden",
                 ".codex/auth.json", ".codex/sessions/readme.jsonl", ".codex/attachments/unrelated.txt"] {
        try write(path)
    }

    let local = try Library(root: root, home: home)
    precondition(local.items.count == 6 && local.items.allSatisfy { $0.kind != "project" })
    precondition(local.chats.count == 3 && local.chats[parent]?.members == [parent, child])
    precondition(local.chats[archived]?.archived == true && local.chats[archived]?.indexed == false)
    precondition(local.items.filter { $0.kind == "history" && $0.owner == parent }.count == 2)
    precondition(local.items.contains { $0.kind == "generated" && $0.owner == parent })
    precondition(local.items.contains { $0.kind == "attachment" && $0.owner == unlinked })
    precondition(local.chats[other]?.blocked == "Recent" && local.chats[parent]?.blocked == "")

    func scan() throws -> Library { try Library(root: root, home: home, projects: true) }
    var library = try scan()
    let shared = library.items.filter { $0.kind == "project" }
    precondition(shared.count == 2 && shared.allSatisfy { library.block($0).isEmpty })
    try library.keep(parent, enabled: true)
    library = try scan()
    precondition(library.chats[parent]?.kept == true && library.chats[other]?.kept == false)
    precondition(library.items.filter { $0.owner == parent }.allSatisfy { library.block($0) == "Kept" })
    precondition(shared.allSatisfy { library.block($0) == "Kept project" })
    try library.keep(parent, enabled: false)
    library = try scan()
    precondition(shared.allSatisfy { library.block($0).isEmpty })

    for (writer, group) in [(child, parent), (archived, archived)] {
        let lock = ".codex/thread-writer-locks/\(writer).lock"
        try write(lock)
        let fd = open(home.appendingPathComponent(lock).path, O_RDONLY)
        defer { close(fd) }
        precondition(fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0)
        library = try scan()
        precondition(library.chats[group]?.blocked == "Recent")
        precondition(flock(fd, LOCK_UN) == 0)
        library = try scan()
        precondition(library.chats[group]?.blocked == "")
    }
}
