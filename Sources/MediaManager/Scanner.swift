import AVFoundation
import Foundation
import ImageIO

enum ScanScope: Equatable {
    case wholeMac
    case folder(URL)

    var title: String {
        switch self {
        case .wholeMac: return "Whole Mac"
        case .folder(let url): return url.lastPathComponent
        }
    }

    /// Whole Mac means your home folder, the shared folder and connected drives. System files hold no personal media.
    var roots: [URL] {
        if case .folder(let url) = self { return [url] }
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRootFileSystemKey]
        let fm = FileManager.default
        let drives = (fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).filter { url in
            guard url.path.hasPrefix("/Volumes/"), let v = try? url.resourceValues(forKeys: keys) else { return false }
            let isBackup = ["Backups.backupdb", "backup_manifest.plist"].contains { fm.fileExists(atPath: url.appendingPathComponent($0).path) }
            return v.volumeIsLocal == true && v.volumeIsReadOnly == false && v.volumeIsRootFileSystem != true && !isBackup
        }
        return [fm.homeDirectoryForCurrentUser, URL(fileURLWithPath: "/Users/Shared")] + drives
    }
}

struct ScanProgress {
    var found = 0
    var added = 0
    var unreadable = 0
    var folder = ""
}

/// Walks folders and adds media to the store. Only reads files, never changes them.
struct MediaScan {
    let store: Store
    let skipSmallImages: Bool

    static let smallImage: Int64 = 20_000
    private static let skippedFolders: Set<String> = ["node_modules", "site-packages", "Pods"]
    private static let skippedPackages: Set<String> = ["app", "photoslibrary", "photolibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle"]

    func run(_ scope: ScanScope, report: @escaping (ScanProgress) -> Void) async throws -> ScanProgress {
        var progress = ScanProgress()
        var lastReport = Date.distantPast
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path

        for root in scope.roots {
            var unreadable = 0
            let walker = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in unreadable += 1; return true })

            while let url = walker?.nextObject() as? URL {
                try Task.checkCancellation()
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isDirectory == true {
                    if url.path == library || Self.skippedFolders.contains(url.lastPathComponent)
                        || Self.skippedPackages.contains(url.pathExtension.lowercased()) { walker?.skipDescendants() }
                    continue
                }
                guard values.isRegularFile == true, let kind = MediaKind.of(url) else { continue }
                let size = Int64(values.fileSize ?? 0)
                if size == 0 || (skipSmallImages && kind == .image && size < Self.smallImage) { continue }

                progress.found += 1
                if try !store.contains(path: url.path) {
                    var info = stat()
                    guard lstat(url.path, &info) == 0 else { continue }
                    let fileDate = [values.creationDate, values.contentModificationDate].compactMap { $0 }.min() ?? Date()
                    // Files that live only in iCloud would be downloaded just to read their date, so use the file date.
                    let isInCloudOnly = info.st_flags & 0x4000_0000 != 0
                    let taken = isInCloudOnly ? nil : await Self.dateTaken(url, kind)
                    let item = MediaItem(path: url.path, kind: kind, size: size, inode: Int64(bitPattern: UInt64(info.st_ino)), mediaDate: taken ?? fileDate)
                    if try store.add(item) { progress.added += 1 }
                }
                if Date().timeIntervalSince(lastReport) > 0.2 {
                    lastReport = Date()
                    progress.folder = url.deletingLastPathComponent().path
                    report(progress)
                }
            }
            progress.unreadable += unreadable
            try store.removeGone(under: root.path)
        }
        return progress
    }

    static func dateTaken(_ url: URL, _ kind: MediaKind) async -> Date? {
        if kind == .image {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
            let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any]
            guard let text = exif?[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy:MM:dd HH:mm:ss"
            return format.date(from: text)
        }
        guard ["mov", "mp4", "m4v", "m4a", "3gp"].contains(url.pathExtension.lowercased()),
              let entry = try? await AVURLAsset(url: url).load(.creationDate),
              let date = try? await entry.load(.dateValue) else { return nil }
        // Some encoders write an empty date, which reads as 1904 or 1970.
        return date.timeIntervalSince1970 > 86_400 ? date : nil
    }
}
