import Foundation

func runCodexLoginTests() throws {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: directory) }
    let cli = directory.appendingPathComponent("codex")
    precondition(CodexLogin(paths: [cli.path]).status() == "missing")

    func fake(_ commands: String) throws -> CodexLogin {
        try ("#!/bin/sh\n" + commands).write(to: cli, atomically: true, encoding: .utf8)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        return CodexLogin(paths: [cli.path])
    }

    let login = try fake("""
        case "$*" in
          'login status') echo 'Logged in using ChatGPT' >&2 ;;
          'login') exit 0 ;;
          *) exit 1 ;;
        esac
        """)
    precondition(login.status() == "chatgpt")
    try login.signIn()
    let other = try fake("echo 'Logged in using an API key'")
    precondition(other.status() == "other")
    let signedOut = try fake("echo 'Not logged in' >&2; exit 1")
    precondition(signedOut.status() == "signedOut")
    let failed = try fake("exit 2")
    precondition(failed.status() == "error")
    do {
        try failed.signIn()
        preconditionFailure("Failed login must throw")
    } catch {}
}
