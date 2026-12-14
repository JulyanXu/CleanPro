import Darwin
import Foundation

struct SafeFile: Equatable {
    let url: URL
    let size: Int64
    let modified: Date

    private let device: dev_t
    private let inode: ino_t
    private let mtimeNanos: Int
    private let ctimeSeconds: Int
    private let ctimeNanos: Int

    init?(_ url: URL) {
        let path = url.path
        var info = stat()
        // Like lstat, but also refuse symlinks anywhere above the file.
        guard url.isFileURL, path.hasPrefix("/"), !path.utf8.contains(0),
              !path.split(separator: "/").contains(".."),
              fstatat(AT_FDCWD, path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { return nil }

        self.url = url
        size = info.st_size
        device = info.st_dev
        inode = info.st_ino
        mtimeNanos = info.st_mtimespec.tv_nsec
        modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(mtimeNanos) / 1e9)
        ctimeSeconds = info.st_ctimespec.tv_sec
        ctimeNanos = info.st_ctimespec.tv_nsec
    }

    func moveToTrash() throws {
        guard SafeFile(url) == self else {
            throw CocoaError(.fileWriteUnknown, userInfo: [
                NSLocalizedDescriptionKey: "File changed or unavailable. Scan again before cleaning.",
                NSURLErrorKey: url
            ])
        }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}
