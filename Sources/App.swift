import AppKit
import WebKit

@main
final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private var window: NSWindow!
    private var web: WKWebView!
    private var library: Library?
    private let cli = CodexLogin()
    private var busy = false
    private var revision = UUID().uuidString
    private let page = Bundle.main.url(forResource: "index", withExtension: "html")!

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let main = NSMenu()
        main.addItem(withTitle: "About CleanPro", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        main.addItem(.separator())
        main.addItem(withTitle: "Quit CleanPro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "CleanPro", action: nil, keyEquivalent: "").submenu = main
        let edit = NSMenu(title: "Edit")
        for (title, key) in [("Cut","x"),("Copy","c"),("Paste","v"),("Select All","a")] {
            let selector = title == "Select All" ? "selectAll:" : title.lowercased() + ":"
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "cleanpro")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1190, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.contentMinSize = NSSize(width: 910, height: 600)
        window.appearance = NSAppearance(named: .aqua)
        window.title = "CleanPro"
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("CleanPro")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url == page ? .allow : .cancel)
    }

    private func confirm(_ title: String, _ detail: String, _ action: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: action).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url == page,
              let body = message.body as? [String: Any], let action = body["action"] as? String else { reply(nil, "Invalid request"); return }
        if action == "online" {
            NSWorkspace.shared.open(URL(string: "https://chatgpt.com/#settings/DataControls")!)
            reply(true, nil)
            return
        }
        if action == "status" || action == "login" {
            DispatchQueue.global().async { [self] in
                do {
                    if action == "login" { try cli.signIn() }
                    let status = cli.status()
                    DispatchQueue.main.async { reply(status, nil) }
                } catch { DispatchQueue.main.async { reply(nil, error.localizedDescription) } }
            }
            return
        }
        guard !busy, action == "scan" || body["revision"] as? String == revision else { reply(nil, "Scan again before continuing."); return }
        let files = body["files"] as? [Int] ?? []
        let ids = body["chats"] as? [String] ?? []
        if action == "reveal", let index = files.first, let library, library.items.indices.contains(index) {
            NSWorkspace.shared.activateFileViewerSelecting([library.items[index].file.url])
            reply(true, nil)
            return
        }
        if action == "trash" {
            guard confirm("Move \(files.count) selected file\(files.count == 1 ? "" : "s") to Trash?", "Codex databases stay intact. Moving transcripts may prevent a chat from reopening. Files remain in Trash until you empty it.", "Move to Trash") else { reply(false, nil); return }
        }
        if action == "delete" {
            guard confirm("Permanently delete \(ids.count) local chat\(ids.count == 1 ? "" : "s")?", "Codex will delete these saved chats and their subchats. This bypasses Trash and cannot be undone. Backups, project files and online history are separate.", "Delete permanently") else { reply(false, nil); return }
        }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                var note = ""
                if action == "scan" {
                    library = try Library(projects: body["projects"] as? Bool ?? false)
                } else {
                    guard var current = library else { throw Library.stale }
                    switch action {
                    case "keep":
                        guard let id = ids.first, let enabled = body["enabled"] as? Bool else { throw Library.stale }
                        try current.keep(id, enabled: enabled)
                        library = current
                    case "trash":
                        let moved = try current.trash(files)
                        note = "Moved \(moved) of \(files.count) files to Trash."
                    case "delete":
                        let count = try current.deleteChats(ids, using: cli) { index in
                            DispatchQueue.main.async {
                                self.web.evaluateJavaScript("showProgress(\(index),\(ids.count))", completionHandler: nil)
                            }
                        }
                        note = "Verified deletion of \(count) of \(ids.count) chat groups." + (count == ids.count ? "" : " Some chats changed, could not be deleted or still have local records. Review the new scan.")
                    case "backup":
                        try current.prepareStore(backups: true)
                        _ = try backupDatabases(current.databases, to: current.backupFolder)
                        note = "Database backup created and verified."
                    default: throw CleanError("Unknown request.")
                    }
                    if action != "keep" {
                        if action == "trash" || action == "delete" { library = nil }
                        library = try Library(projects: current.projectsScanned)
                    }
                }
                guard let library else { throw Library.stale }
                var result = library.payload()
                if body["sessions"] as? Bool == true {
                    result["sessions"] = try library.sessionRows()
                }
                result["note"] = note
                let data = result
                DispatchQueue.main.async {
                    self.revision = UUID().uuidString
                    self.busy = false
                    reply(data.merging(["revision": self.revision]) { _, new in new }, nil)
                }
            } catch {
                DispatchQueue.main.async { self.busy = false; reply(nil, error.localizedDescription) }
            }
        }
    }
}
