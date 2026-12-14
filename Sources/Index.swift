import Foundation
import SQLite3

struct CleanError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct ThreadInfo {
    var title = ""
    var folder = ""
    var updated: Int64 = 0
    var archived = false
    var pinned = false
    var parent = ""
    var rollout = ""
    var spawned = false
    var source = ""
    var nickname = ""
}

func databaseFiles(in root: URL) throws -> [URL] {
    let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    return ["state", "thread_history", "turn_metadata"].compactMap { prefix in
        files.filter { $0.lastPathComponent.range(of: "^\(prefix)_[0-9]+[.]sqlite$", options: .regularExpression) != nil }
             .max { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

// Read only metadata. Rollout files can be compressed, renamed or absent.
func threadIndex(at root: URL) throws -> [String: ThreadInfo] {
    var threads = [String: ThreadInfo]()
    guard let state = try databaseFiles(in: root).first(where: { $0.lastPathComponent.hasPrefix("state_") }) else {
        let index = root.appendingPathComponent("session_index.jsonl")
        if SafeFile(index) != nil {
            for line in try Data(contentsOf: index).split(separator: 10) {
                if let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                   let id = entry["id"] as? String, UUID(uuidString: id) != nil {
                    threads[id] = ThreadInfo(title: entry["thread_name"] as? String ?? "")
                }
            }
        }
        return threads
    }
    let failure = CleanError("Cannot read the Codex chat index. Close Codex and scan again.")
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard SafeFile(state) != nil, sqlite3_open_v2(state.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK else { throw failure }
    sqlite3_busy_timeout(db, 1500)
    func rows(_ query: String, read: ([String]) -> Void) throws {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { throw failure }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                read((0..<sqlite3_column_count(statement)).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? "" })
            case SQLITE_DONE: return
            default: throw failure
            }
        }
    }
    try rows("BEGIN") { _ in }
    var columns = Set<String>()
    try rows("PRAGMA table_info(threads)") { columns.insert($0[1]) }
    guard columns.contains("id") else { throw failure }
    let fields = ["id","name","title","cwd","updated_at","archived","is_pinned","attached_thread_parent_id","rollout_path","source","agent_nickname"]
    let select = fields.map { columns.contains($0) ? $0 : "NULL" }.joined(separator: ",")
    try rows("SELECT \(select) FROM threads") { row in
        guard UUID(uuidString: row[0]) != nil else { return }
        let title = (row[1].isEmpty ? row[2] : row[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        threads[row[0]] = ThreadInfo(title: String(title.prefix(200)), folder: row[3], updated: Int64(row[4]) ?? 0,
                                     archived: row[5] == "1", pinned: row[6] == "1", parent: row[7], rollout: row[8],
                                     source: row[9], nickname: row[10])
    }
    var hasEdges = false
    try rows("SELECT 1 FROM sqlite_master WHERE type='table' AND name='thread_spawn_edges'") { _ in hasEdges = true }
    if hasEdges {
        try rows("SELECT parent_thread_id, child_thread_id FROM thread_spawn_edges") { row in
            guard UUID(uuidString: row[1]) != nil, UUID(uuidString: row[0]) != nil else { return }
            threads[row[1], default: ThreadInfo()].parent = row[0]
            threads[row[1]]?.spawned = true
        }
    }
    return threads
}
