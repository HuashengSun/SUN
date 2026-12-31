import Foundation

/// Stores finished TXT logs in Documents/TujiRecords. The app exposes Documents in the Files app
/// (UIFileSharingEnabled), so iOS users can also browse, copy and back up their tracks there.
final class RecordingsRepository {
    static let directoryName = "TujiRecords"
    private let fileManager = FileManager.default

    func recordsDirectory() throws -> URL {
        let documents = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = documents.appendingPathComponent(Self.directoryName, isDirectory: true)
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            if !isDirectory.boolValue {
                throw NSError(
                    domain: "TuJi.Storage",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "记录路径不是文件夹：\(directory.path)"]
                )
            }
        } else {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    @discardableResult
    func createRecordingFile(nowMillis: Int64, timeZone: TimeZone = .current) throws -> URL {
        let directory = try recordsDirectory()
        let stamp = TimeFormat.fileStamp(nowMillis, timeZone: timeZone)
        var fileURL = directory.appendingPathComponent("GNSS_IMU_\(stamp).txt")
        var suffix = 2
        while fileManager.fileExists(atPath: fileURL.path) {
            let padded = String(format: "%02d", suffix)
            fileURL = directory.appendingPathComponent("GNSS_IMU_\(stamp)_\(padded).txt")
            suffix += 1
            if suffix > 9_999 {
                throw NSError(
                    domain: "TuJi.Storage",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "无法生成唯一的记录文件名"]
                )
            }
        }
        guard fileManager.createFile(atPath: fileURL.path, contents: nil) else {
            throw NSError(
                domain: "TuJi.Storage",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "无法创建记录文件：\(fileURL.path)"]
            )
        }
        return fileURL
    }

    func listRecordings() -> [RecordedFile] {
        guard let directory = try? recordsDirectory(),
              let urls = try? fileManager.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        return urls.compactMap { url -> RecordedFile? in
            guard url.pathExtension.lowercased() == "txt" else { return nil }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { return nil }
            return RecordedFile(
                fileURL: url,
                name: url.lastPathComponent,
                modified: values.contentModificationDate ?? Date.distantPast,
                sizeBytes: Int64(values.fileSize ?? 0)
            )
        }
        .sorted { $0.modified > $1.modified }
    }

    func isOwnedFile(_ fileURL: URL) -> Bool {
        guard let directory = try? recordsDirectory() else { return false }
        let parent = fileURL.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent == directory.standardizedFileURL.resolvingSymlinksInPath()
    }

    @discardableResult
    func delete(_ fileURL: URL) -> Bool {
        guard isOwnedFile(fileURL) else { return false }
        do {
            try fileManager.removeItem(at: fileURL)
            return true
        } catch {
            return false
        }
    }
}
