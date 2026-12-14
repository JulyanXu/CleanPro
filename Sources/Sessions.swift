import Foundation
import SQLite3

private struct Reference: Decodable {
    let id: String?
    let session_id: String?
    let thread_name: String?
    let ts: Int64?
}

private struct Turn {
    let status: String
    let updated: Int64
}

// Query only the most recent recorded turn of each thread. This is not live process state.
private func lastTurns(_ url: URL) throws -> [String: Turn] {
    var db: OpaquePointer?
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement); sqlite3_close(db) }
    let error = CleanError("Cannot read recorded turn statuses. Check access to the Codex history database.")
    guard SafeFile(url) != nil,
          sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK else { throw error }
    sqlite3_busy_timeout(db, 1500)
    let query = """
        SELECT thread_id, status, COALESCE(completed_at, started_at, 0)
        FROM thread_turns AS t
        WHERE NOT EXISTS (SELECT 1 FROM thread_turns AS newer
          WHERE newer.thread_id=t.thread_id AND newer.rollout_ordinal>t.rollout_ordinal)
        """
    guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { throw error }
    var result = [String: Turn]()
    while true {
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let key = sqlite3_column_text(statement, 0), let status = sqlite3_column_text(statement, 1) else { continue }
            let id = String(cString: key)
            if UUID(uuidString: id) != nil {
                result[id] = Turn(status: String(cString: status), updated: sqlite3_column_int64(statement, 2))
            }
        case SQLITE_DONE: return result
        default: throw error
        }
    }
}

extension Library {
    // Additional references are visible only here. They must never create deletion targets.
    func sessionRows() throws -> [[String: Any]] {
        let history = databases.first { $0.lastPathComponent.hasPrefix("thread_history_") }
        let turns = try history.map(lastTurns) ?? [:]
        let hasState = databases.contains { $0.lastPathComponent.hasPrefix("state_") }
        var records = threads
        for name in ["session_index.jsonl", "history.jsonl"] {
            let url = root.appendingPathComponent(name)
            guard SafeFile(url) != nil else { continue }
            let decoder = JSONDecoder()
            for line in try Data(contentsOf: url).split(separator: 10) {
                guard let entry = try? decoder.decode(Reference.self, from: line),
                      let id = entry.id ?? entry.session_id, UUID(uuidString: id) != nil else { continue }
                var info = records[id] ?? ThreadInfo()
                if info.title.isEmpty, let title = entry.thread_name { info.title = String(title.prefix(200)) }
                info.updated = max(info.updated, entry.ts ?? 0)
                records[id] = info
            }
        }
        var groups = [String: String]()
        for (root, chat) in chats {
            for id in chat.members { groups[id] = root }
        }
        var logs = [String: Int]()
        for item in items where item.kind == "history" {
            guard let id = rolloutID(item.file.url.lastPathComponent) else { continue }
            logs[id, default: 0] += 1
            var info = records[id] ?? ThreadInfo()
            info.updated = max(info.updated, Int64(item.file.modified.timeIntervalSince1970))
            records[id] = info
        }
        for id in turns.keys where records[id] == nil { records[id] = ThreadInfo() }

        return records.map { id, info in
            let group = groups[id] ?? ""
            let indexed = hasState && threads[id] != nil
            let kind: String
            if !indexed { kind = logs[id] == nil ? "Reference" : "File only" }
            else if info.spawned { kind = "Subchat" }
            else if !info.parent.isEmpty { kind = "Side chat" }
            else if info.source == "exec" { kind = "Exec" }
            else { kind = "Chat" }
            let title = info.title.isEmpty ? info.nickname : info.title
            return [
                "id": id, "kind": kind, "indexed": indexed, "group": group,
                "parent": info.parent, "folder": info.folder, "archived": info.archived,
                "title": title.isEmpty ? kind + " · " + id.suffix(8) : title,
                "turn": turns[id]?.status ?? "", "logs": logs[id] ?? 0,
                "updated": max(info.updated, turns[id]?.updated ?? 0),
                "busy": writerBusy(root.appendingPathComponent("thread-writer-locks/\(id).lock"))
            ]
        }
    }
}
