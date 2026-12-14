import Foundation
import SQLite3

func runCleanupTests() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    let folder = root.appendingPathComponent("sessions")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let ids = (0..<3).map { _ in UUID().uuidString.lowercased() }
    let state = root.appendingPathComponent("state_5.sqlite")
    var db: OpaquePointer?
    precondition(sqlite3_open(state.path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    func sql(_ text: String) { precondition(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK) }
    sql("CREATE TABLE threads (id TEXT, title TEXT, is_pinned INT, rollout_path TEXT)")
    for id in ids {
        let file = folder.appendingPathComponent("rollout-\(id).jsonl")
        try Data(id.utf8).write(to: file)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: file.path)
        sql("INSERT INTO threads VALUES ('\(id)','Test',0,'\(file.path)')")
    }
    var original = try Library(root: root)
    let first = original.items.firstIndex { $0.owner == ids[0] }!
    var moved = [SafeFile]()
    func attempt(_ selection: [Int]) -> Int? {
        try? original.trash(selection) { moved.append($0) }
    }
    precondition(attempt([]) == nil && attempt([first,first]) == nil && attempt([-1]) == nil)
    var secondWindow = original
    try secondWindow.keep(ids[0], enabled: true)
    precondition(attempt([first]) == nil && moved.isEmpty)
    try secondWindow.keep(ids[0], enabled: false)
    precondition(attempt([first]) == 1 && moved == [original.items[first].file])
    try Data("changed".utf8).write(to: moved[0].url)
    precondition(attempt([first]) == nil && moved.count == 1)

    let cli = root.appendingPathComponent("test-cli")
    let script = """
        #!/bin/sh
        set -eu
        test "$CODEX_HOME" = "\(root.path)"
        test "$1" = delete && test "$3" = --force
        test "$2" = "\(ids[1])" || exit 1
        /usr/bin/sqlite3 "$CODEX_HOME/state_5.sqlite" "delete from threads where id='$2'"
        /bin/rm "$CODEX_HOME/sessions/rollout-$2.jsonl"
        """
    try script.write(to: cli, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    let fake = CodexLogin(paths: [cli.path])
    original = try Library(root: root)
    let deleted = try original.deleteChats([ids[1],ids[2]], using: fake) { step in
        if step == 2 { sql("UPDATE threads SET is_pinned=1 WHERE id='\(ids[2])'") }
    }
    let remaining = try Library(root: root)
    precondition(deleted == 1 && remaining.chats.count == 2 && remaining.chats[ids[2]]?.pinned == true)
    let refused = try? remaining.deleteChats([ids[2]], using: fake) { _ in }
    precondition(refused == nil)
}
