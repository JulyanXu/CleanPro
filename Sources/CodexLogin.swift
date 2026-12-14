import Foundation

struct CodexLogin {
    private let executable: String?

    init(paths: [String] = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex"
    ]) {
        executable = paths.first(where: FileManager.default.isExecutableFile(atPath:))
    }

    func status() -> String {
        guard executable != nil else { return "missing" }
        guard let (code, text) = try? run(["login", "status"]) else { return "error" }
        if code != 0 { return text.contains("not logged in") ? "signedOut" : "error" }
        return text.contains("logged in using chatgpt") ? "chatgpt" : "other"
    }

    func signIn() throws {
        let (code, _) = try run(["login"])
        if code != 0 {
            throw NSError(domain: "CodexLogin", code: Int(code), userInfo: [
                NSLocalizedDescriptionKey: "Codex sign-in did not complete. Please try again."
            ])
        }
    }

    func deleteChat(_ id: String, root: URL) throws -> Bool {
        guard UUID(uuidString: id) != nil else { return false }
        return try run(["delete", id, "--force"], root: root).0 == 0
    }

    private func run(_ arguments: [String], root: URL = Library.codex) throws -> (Int32, String) {
        guard let executable else { throw CocoaError(.fileNoSuchFile) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment
        process.environment?["CODEX_HOME"] = root.path
        process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        process.environment?["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        let output = arguments.last == "status" ? Pipe() : nil
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output?.fileHandleForWriting ?? FileHandle.nullDevice
        process.standardError = process.standardOutput
        try process.run()
        output?.fileHandleForWriting.closeFile()
        let data = output?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self).lowercased())
    }
}
