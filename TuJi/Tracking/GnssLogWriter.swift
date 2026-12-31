import Foundation

enum GnssLogWriterError: LocalizedError {
    case encodingFailed
    case notOpen

    var errorDescription: String? {
        switch self {
        case .encodingFailed: return "无法编码 UTF-8 文本"
        case .notOpen: return "记录文件已关闭"
        }
    }
}

/// Owns one TXT file for the duration of a recording. Metadata and the CSV header are written at
/// creation; every row is written immediately to the file descriptor so an app/process kill keeps
/// all completed rows. Heavy power-loss `synchronize()` calls happen only when the file is finished
/// or closed, not on every 0.2 s row. Not thread-safe: the engine calls it on the main thread.
final class GnssLogWriter {
    let fileURL: URL
    private var handle: FileHandle?
    private(set) var rowsWritten: Int64 = 0
    private var closed = false

    init(fileURL: URL, metadata: LogMetadata, zone: TimeZone = .current) throws {
        self.fileURL = fileURL
        self.handle = try FileHandle(forWritingTo: fileURL)
        do {
            try write(LogFormatter.header(meta: metadata, zone: zone))
        } catch {
            try? handle?.close()
            handle = nil
            closed = true
            throw error
        }
    }

    /// Appends one row. Callers catch the error, finish the file best-effort and stop recording.
    func append(_ sample: LogSample, zone: TimeZone = .current) throws {
        guard !closed, handle != nil else { throw GnssLogWriterError.notOpen }
        try write(LogFormatter.row(sample: sample, zone: zone) + "\n")
        rowsWritten += 1
    }

    func finish(
        endUtcMillis: Int64,
        reason: String,
        durationMillis: Int64,
        zone: TimeZone = .current
    ) throws {
        guard !closed else { return }
        try write(
            LogFormatter.footer(
                endUtcMillis: endUtcMillis,
                reason: reason,
                durationMillis: durationMillis,
                rows: rowsWritten,
                zone: zone
            )
        )
        try handle?.synchronize()
        try handle?.close()
        handle = nil
        closed = true
    }

    /// Best-effort close for failure paths; a finalised file is left untouched.
    func close() {
        guard !closed else { return }
        try? handle?.synchronize()
        try? handle?.close()
        handle = nil
        closed = true
    }

    deinit {
        close()
    }

    private func write(_ string: String) throws {
        guard let data = string.data(using: .utf8) else { throw GnssLogWriterError.encodingFailed }
        guard let handle else { throw GnssLogWriterError.notOpen }
        try handle.write(contentsOf: data)
    }
}
