#!/usr/bin/env python3
"""Count local Codex records without returning titles, content, paths or command lines."""
import argparse
import json
import os
import re
import sqlite3
from collections import Counter
from contextlib import closing
from pathlib import Path

ID = re.compile(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
TEST = re.compile(
    r"(?:^|&&|\|\||;|\n)\s*(?:[\w.-]+=\S+\s+)*(?:[/\w.-]+/)?"
    r"(?:(?:python[\d.]*\s+-m\s+)?(?:pytest|unittest)|"
    r"(?:(?:npx|bunx)\s+)?(?:vitest|jest|playwright\s+test)|"
    r"(?:npm|pnpm|yarn|bun|cargo|go|swift|make|dotnet|mvn|gradle)\s+(?:run\s+)?test|"
    r"(?:bash\s+|sh\s+)?(?:\./)?test\.sh|xcodebuild\s+test)(?=\s|$|[;|&])"
)


def latest(root, name):
    versions = {}
    for p in root.glob(name + "_*.sqlite"):
        version = p.stem[len(name) + 1:]
        if version.isdigit():
            versions[int(version)] = p
    if not versions:
        return None
    path = versions[max(versions)]
    if path.is_symlink() or not path.is_file():
        raise ValueError("Cannot safely open the local index")
    return sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=2)


def inventory(root, find=None):
    if not root.is_dir():
        raise ValueError("Codex home is unavailable")
    ids, children, side, executions, archived = set(), set(), set(), set(), set()
    statuses, tests, missing = {}, set(), []
    state = latest(root, "state")
    if state is None:
        missing.append("state")
    else:
        with closing(state):
            columns = {r[1] for r in state.execute("PRAGMA table_info(threads)")}
            fields = ["source", "archived", "attached_thread_parent_id"]
            extras = ", ".join(key if key in columns else "NULL" for key in fields)
            for key, source, hidden, parent in state.execute("SELECT id, " + extras + " FROM threads"):
                if not ID.fullmatch(key or ""):
                    continue
                ids.add(key)
                if parent:
                    side.add(key)
                if source == "exec":
                    executions.add(key)
                if hidden:
                    archived.add(key)
            if state.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='thread_spawn_edges'").fetchone():
                children = {row[0] for row in state.execute("SELECT child_thread_id FROM thread_spawn_edges")} & ids
    history = latest(root, "thread_history")
    if history is None:
        missing.append("thread_history")
    else:
        with closing(history):
            for key, status in history.execute("""
                SELECT thread_id, status FROM thread_turns AS t
                WHERE NOT EXISTS (SELECT 1 FROM thread_turns AS newer
                  WHERE newer.thread_id=t.thread_id AND newer.rollout_ordinal>t.rollout_ordinal)
            """):
                if ID.fullmatch(key or ""):
                    statuses[key] = status if status in {"completed", "failed", "interrupted", "inProgress"} else "unknown"
            if find == "tests":
                for key, command in history.execute("""
                    SELECT thread_id, json_extract(item_json, '$.command')
                    FROM thread_items WHERE item_type='commandExecution' AND json_valid(item_json)
                """):
                    if ID.fullmatch(key or "") and isinstance(command, str) and TEST.search(command):
                        tests.add(key)

    logs = []
    for folder in ("sessions", "archived_sessions"):
        base = root / folder
        if base.is_symlink():
            continue
        for path in base.rglob("rollout-*.jsonl*"):
            match = ID.search(path.name)
            if match and path.name.endswith((".jsonl", ".jsonl.zst")) and not path.is_symlink() and path.is_file():
                logs.append(match.group())
    refs = set()
    for filename, field in [("session_index.jsonl", "id"), ("history.jsonl", "session_id")]:
        path = root / filename
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                for line in stream:
                    try:
                        entry = json.loads(line)
                    except (ValueError, UnicodeError):
                        continue
                    key = entry.get(field) if isinstance(entry, dict) else None
                    if isinstance(key, str) and ID.fullmatch(key):
                        refs.add(key)

    subchats = children | side
    transcripts = set(logs)
    result = {
        "state_threads": len(ids), "top_level": len(ids - subchats), "subchats": len(subchats),
        "exec_sessions": len(executions), "archived": len(archived),
        "transcript_files": len(logs), "threads_without_transcript": len(ids - transcripts),
        "other_references": len((refs | statuses.keys()) - ids - transcripts),
        "unique_local_ids": len(ids | transcripts | refs | statuses.keys()),
        "last_recorded_turn": dict(Counter(statuses.values())), "missing_databases": missing,
    }
    if find:
        hits = {"exec": executions, "subchats": subchats, "tests": tests,
                "in-progress": {key for key, status in statuses.items() if status == "inProgress"}}[find]
        result["matching_sessions"] = len(hits)
        result["id_suffixes"] = sorted(key[-8:] for key in hits)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--find", choices=("exec", "subchats", "in-progress", "tests"))
    args = parser.parse_args()
    try:
        home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").expanduser().absolute()
        print(json.dumps(inventory(home, args.find), indent=2))
    except (OSError, ValueError, sqlite3.Error):
        parser.exit(1, "Could not read the local Codex indexes. Check access and schema compatibility.\n")
