import Foundation
import SQLite3

func runSessionTests() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    let logs = root.appendingPathComponent("sessions")
    try fm.createDirectory(at: logs, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    func create(_ filename: String, _ schema: String) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        precondition(sqlite3_open(root.appendingPathComponent(filename).path, &db) == SQLITE_OK)
        precondition(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)
    }

    let parent = UUID().uuidString, child = UUID().uuidString, side = UUID().uuidString
    let exec = UUID().uuidString, old = UUID().uuidString, index = UUID().uuidString, cli = UUID().uuidString
    create("state_5.sqlite", """
        CREATE TABLE threads (id TEXT, title TEXT, source TEXT, agent_nickname TEXT, archived INT, attached_thread_parent_id TEXT);
        INSERT INTO threads VALUES
            ('\(parent)','Group','cli',NULL,0,NULL), ('\(child)','','subagent','Explorer',0,NULL),
            ('\(side)','Review','cli',NULL,0,'\(parent)'), ('\(exec)','Runner','exec',NULL,1,NULL);
        CREATE TABLE thread_spawn_edges (parent_thread_id TEXT, child_thread_id TEXT);
        INSERT INTO thread_spawn_edges VALUES ('\(parent)','\(child)');
        """)
    create("thread_history_1.sqlite", """
        CREATE TABLE thread_turns (thread_id TEXT, rollout_ordinal INT, status TEXT, started_at INT, completed_at INT);
        INSERT INTO thread_turns VALUES
            ('\(child)',0,'inProgress',1,NULL), ('\(child)',1,'completed',2,3),
            ('\(exec)',0,'inProgress',4,NULL), ('\(old)',0,'interrupted',5,NULL);
        CREATE TABLE thread_items (thread_id TEXT, item_type TEXT, item_json TEXT);
        INSERT INTO thread_items VALUES
            ('\(child)','commandExecution','{"command":"echo pytest"}'),
            ('\(exec)','commandExecution','{"command":"python3 -m pytest -k private-marker"}'),
            ('\(side)','commandExecution','{"command":"cd app && npm test"}'),
            ('\(parent)','userMessage','{"command":"pytest"}');
        """)
    try Data([1]).write(to: logs.appendingPathComponent("rollout-date-\(child).jsonl.zst"))
    try Data("{\"id\":\"\(index)\",\"thread_name\":\"Earlier session\"}\n".utf8)
        .write(to: root.appendingPathComponent("session_index.jsonl"))
    try Data("{\"session_id\":\"\(cli)\",\"ts\":10,\"text\":\"private-marker\"}\n".utf8)
        .write(to: root.appendingPathComponent("history.jsonl"))

    let app = try Library(root: root)
    let rows = try app.sessionRows()
    let sessions = Dictionary(uniqueKeysWithValues: rows.map { ($0["id"] as! String, $0) })
    precondition(rows.count == 7 && app.chats.count == 2 && app.items.count == 1)
    precondition(sessions[child]?["title"] as? String == "Explorer")
    precondition(sessions[child]?["turn"] as? String == "completed")
    precondition(sessions[child]?["logs"] as? Int == 1 && sessions[child]?["group"] as? String == parent)
    precondition(sessions[side]?["kind"] as? String == "Side chat" && sessions[exec]?["kind"] as? String == "Exec")
    precondition(sessions[exec]?["turn"] as? String == "inProgress")
    for id in [old, index, cli] {
        precondition(sessions[id]?["kind"] as? String == "Reference" && app.chats[id] == nil)
    }
    let json = try JSONSerialization.data(withJSONObject: rows)
    precondition(!String(decoding: json, as: UTF8.self).contains("private-marker"))

    // Cross-check the standalone skill against the exact same disposable store.
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = ["python3", "-I", "-B", ".agents/skills/cleanpro/scripts/inventory.py", "--find", "tests"]
    task.environment = ProcessInfo.processInfo.environment.merging(["CODEX_HOME": root.path]) { _, value in value }
    let output = Pipe()
    task.standardOutput = output
    try task.run()
    let report = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    precondition(task.terminationStatus == 0)
    let result = try JSONSerialization.jsonObject(with: report) as! [String: Any]
    precondition(result["unique_local_ids"] as? Int == sessions.count && result["top_level"] as? Int == app.chats.count)
    precondition(result["other_references"] as? Int == 3 && result["exec_sessions"] as? Int == 1)
    precondition(result["subchats"] as? Int == 2 && result["threads_without_transcript"] as? Int == 3)
    precondition(result["id_suffixes"] as? [String] == [String(exec.suffix(8)), String(side.suffix(8))].sorted())
    precondition(!String(decoding: report, as: UTF8.self).contains("private-marker"))
}
