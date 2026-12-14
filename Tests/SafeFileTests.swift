import Foundation

func runSafeFileTests() throws {
    let manager = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: root) }

    func expectRefusal(_ snapshot: SafeFile) {
        do {
            try snapshot.moveToTrash()
            preconditionFailure("Unexpectedly trashed a changed file")
        } catch {}
    }

    let file = root.appendingPathComponent("output.txt")
    let link = root.appendingPathComponent("link")
    precondition(SafeFile(root) == nil && SafeFile(file) == nil)
    try Data("one".utf8).write(to: file)
    let snapshot = SafeFile(file)!
    precondition(snapshot.size == 3 && SafeFile(file) == snapshot)
    try manager.createSymbolicLink(at: link, withDestinationURL: file)
    precondition(SafeFile(link) == nil)
    try manager.removeItem(at: link)
    try manager.createSymbolicLink(at: link, withDestinationURL: root)
    precondition(SafeFile(link.appendingPathComponent("output.txt")) == nil)
    try manager.removeItem(at: link)

    try Data("two".utf8).write(to: file)
    try manager.setAttributes([.modificationDate: snapshot.modified], ofItemAtPath: file.path)
    expectRefusal(snapshot)
    let rewritten = SafeFile(file)!
    try Data("two".utf8).write(to: file, options: .atomic)
    expectRefusal(rewritten)
    let replacement = SafeFile(file)!
    try manager.linkItem(at: file, to: link)
    precondition(SafeFile(file) == nil && SafeFile(link) == nil)
    expectRefusal(replacement)
    try manager.removeItem(at: link)
    let beforeRemoval = SafeFile(file)!
    try manager.removeItem(at: file)
    expectRefusal(beforeRemoval)
}
