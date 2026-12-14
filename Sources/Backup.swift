import Foundation
import SQLite3

func backupDatabases(_ sources: [URL], to directory: URL) throws -> URL {
    guard let first = sources.first else { throw CleanError("No local chat databases found.") }
    let allowed = try databaseFiles(in: first.deletingLastPathComponent()).map(\.path)
    guard directory.isFileURL, sources.allSatisfy({ allowed.contains($0.path) }) else {
        throw CleanError("The chat database list changed. Scan again before backing up.")
    }
    let manager = FileManager.default
    let folder = directory.appendingPathComponent("CleanPro Backup \(UUID().uuidString)", isDirectory: true)
    try manager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    do {
        for source in sources {
            let destination = folder.appendingPathComponent(source.lastPathComponent)
            try copyDatabase(source, to: destination)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        }
        return folder
    } catch {
        try? manager.removeItem(at: folder)
        throw error
    }
}

private func copyDatabase(_ source: URL, to destination: URL) throws {
    let failure = CleanError("Could not back up \(source.lastPathComponent). Check free space and close Codex before retrying.")
    var input: OpaquePointer?
    var output: OpaquePointer?
    defer { sqlite3_close(input); sqlite3_close(output) }
    guard let file = SafeFile(source), file.size >= 100,
          sqlite3_open_v2(source.path, &input, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
          sqlite3_open_v2(destination.path, &output, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK
    else { throw failure }
    sqlite3_busy_timeout(input, 1500)
    sqlite3_busy_timeout(output, 1500)
    guard let backup = sqlite3_backup_init(output, "main", input, "main") else { throw failure }
    // A single step holds one read snapshot, including transactions committed to the WAL.
    let result = sqlite3_backup_step(backup, -1)
    guard sqlite3_backup_finish(backup) == SQLITE_OK, result == SQLITE_DONE else { throw failure }
    // Leave a single self-contained database readable without a writable WAL directory.
    var persistWAL: Int32 = 0
    guard sqlite3_file_control(output, "main", SQLITE_FCNTL_PERSIST_WAL, &persistWAL) == SQLITE_OK,
          sqlite3_exec(output, "PRAGMA journal_mode=DELETE", nil, nil, nil) == SQLITE_OK
    else { throw failure }

    var check: OpaquePointer?
    defer { sqlite3_finalize(check) }
    guard sqlite3_prepare_v2(output, "PRAGMA integrity_check(1)", -1, &check, nil) == SQLITE_OK,
          sqlite3_step(check) == SQLITE_ROW, let text = sqlite3_column_text(check, 0),
          String(cString: text) == "ok", sqlite3_step(check) == SQLITE_DONE
    else { throw CleanError("The backup of \(source.lastPathComponent) failed its integrity check.") }
}
