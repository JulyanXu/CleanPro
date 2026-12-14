import Foundation

@main
struct Tests {
    static func main() throws {
        try runSafeFileTests()
        try runLibraryTests()
        try runSessionTests()
        try runCleanupTests()
        try runBackupTests()
        try runCodexLoginTests()
        print("All six test suites passed.")
    }
}
