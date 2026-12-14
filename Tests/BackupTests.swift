import Foundation
import SQLite3

func runBackupTests() throws {
    let manager = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    let destination = root.appendingPathComponent("backups")
    try manager.createDirectory(at: destination, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }

    let state = root.appendingPathComponent("state_5.sqlite")
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    precondition(sqlite3_open(state.path, &db) == SQLITE_OK)
    let commands = """
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE chats (id INT);
        INSERT INTO chats VALUES (1);
        BEGIN IMMEDIATE;
        INSERT INTO chats VALUES (2);
        """
    precondition(sqlite3_exec(db, commands, nil, nil, nil) == SQLITE_OK)
    precondition(manager.fileExists(atPath: state.path + "-wal"))
    let folder = try backupDatabases([state], to: destination)
    let files = try manager.contentsOfDirectory(atPath: folder.path)
    precondition(files == ["state_5.sqlite"])
    let permissions = try manager.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
    precondition(permissions == 0o700)

    var copy: OpaquePointer?
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement); sqlite3_close(copy) }
    let path = folder.appendingPathComponent(state.lastPathComponent).path
    let filePermissions = try manager.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    precondition(filePermissions == 0o600)
    precondition(sqlite3_open_v2(path, &copy, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
    precondition(sqlite3_prepare_v2(copy, "SELECT id FROM chats", -1, &statement, nil) == SQLITE_OK)
    precondition(sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int(statement, 0) == 1)
    precondition(sqlite3_step(statement) == SQLITE_DONE)

    let invalid = root.appendingPathComponent("thread_history_1.sqlite")
    try Data(repeating: 0x41, count: 4096).write(to: invalid)
    let unrelated = root.appendingPathComponent("logs_1.sqlite")
    try manager.copyItem(atPath: path, toPath: unrelated.path)
    for group in [[state, invalid], [unrelated], []] {
        do {
            _ = try backupDatabases(group, to: destination)
            preconditionFailure("Unexpected backup of an invalid database set")
        } catch is CleanError {}
    }
    let remaining = try manager.contentsOfDirectory(atPath: destination.path)
    precondition(remaining == [folder.lastPathComponent])
}
