import Foundation

struct ParsedTrack {
    let points: [GeoPoint]
    let totalValidPoints: Int
    /// One UTC timestamp per displayed point; nil when the file has no usable time for that row.
    let timesUtcMillis: [Int64?]
    /// Cumulative route distance from the first valid fix, in metres.
    let distancesFromStartMeters: [Double]
}

enum TrackParseResult {
    case success(ParsedTrack)
    case failure(String)
}

private struct TrackParseFailure: Error {
    let message: String
}

private enum Utf8LineReadError: Error {
    case invalidUtf8
}

/// Minimal streaming UTF-8 line reader. Keeps only the current chunk/line in memory so a long
/// recording can be parsed twice (count, then collect) without loading the whole file or all points.
private final class Utf8LineReader {
    private let handle: FileHandle
    private var buffer: [UInt8] = []
    private var cursor = 0
    private var eof = false

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
    }

    deinit {
        try? handle.close()
    }

    func nextLine() throws -> String? {
        while true {
            if let newline = buffer[cursor...].firstIndex(of: 0x0A) {
                var end = newline
                if end > cursor && buffer[end - 1] == 0x0D { end -= 1 }
                let bytes = buffer[cursor..<end]
                cursor = newline + 1
                if cursor >= 65_536 {
                    buffer.removeFirst(cursor)
                    cursor = 0
                }
                return try decode(bytes)
            }
            if eof {
                guard cursor < buffer.count else { return nil }
                var end = buffer.count
                if end > cursor && buffer[end - 1] == 0x0D { end -= 1 }
                let bytes = buffer[cursor..<end]
                cursor = buffer.count
                return try decode(bytes)
            }
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty {
                eof = true
            } else {
                buffer.append(contentsOf: chunk)
            }
        }
    }

    private func decode(_ bytes: ArraySlice<UInt8>) throws -> String {
        guard let text = String(bytes: bytes, encoding: .utf8) else {
            throw Utf8LineReadError.invalidUtf8
        }
        return text
    }
}

/// Reads TXT files previously produced by TuJi (Android v1.0.0's 35-column files and the current
/// 36-column files are both supported). Columns are looked up by name, never by position.
///
/// Only rows with `gnss_valid=1` and a plottable WGS84 coordinate become track points. Very long
/// tracks are thinned uniformly to `maxDisplayPoints`; `totalValidPoints` still reports the truth.
enum TrajectoryFileParser {
    static let maxDisplayPoints = 5_000
    static let maxTextChars = 30_000_000

    private struct ColumnIndices {
        let gnssValid: Int
        let latitude: Int
        let longitude: Int
        let gnssTime: Int
        let utcTime: Int
        let localTime: Int
        let lastRequired: Int
    }

    /// Two-pass streaming parser used by the app. The first pass counts valid fixes and the second
    /// keeps only uniformly selected display points; the file is reopened between passes. Memory is
    /// bounded by the line buffer and [maxDisplayPoints], not by recording duration or a 30 MB cap.
    /// The caller owns any security-scoped access and must keep it active for both passes.
    static func parse(url: URL) -> TrackParseResult {
        do {
            let totalValid = try countValidRows(url: url)
            let selectedIndices = displayedIndices(totalValid)
            let reader = try Utf8LineReader(url: url)
            let columns = try readHeader(reader)
            var selectedPoints: [GeoPoint] = []
            var selectedTimes: [Int64?] = []
            var selectedDistances: [Double] = []
            selectedPoints.reserveCapacity(selectedIndices.count)
            selectedTimes.reserveCapacity(selectedIndices.count)
            selectedDistances.reserveCapacity(selectedIndices.count)
            var validIndex = 0
            var nextSelection = 0
            var cumulativeDistanceMeters = 0.0
            var previousValidPoint: GeoPoint?

            while let rawLine = try reader.nextLine() {
                let line = normalizedLine(rawLine)
                if line.isEmpty { continue }
                if line.hasPrefix("#") { break }
                guard let row = parseValidRow(line, columns: columns) else { continue }
                if let previous = previousValidPoint {
                    cumulativeDistanceMeters += CoordinateConverter.distanceMeters(from: previous, to: row.point)
                }
                previousValidPoint = row.point
                if nextSelection < selectedIndices.count && validIndex == selectedIndices[nextSelection] {
                    selectedPoints.append(row.point)
                    selectedTimes.append(row.timeUtcMillis)
                    selectedDistances.append(cumulativeDistanceMeters)
                    nextSelection += 1
                }
                validIndex += 1
            }
            guard validIndex == totalValid, nextSelection == selectedIndices.count else {
                throw TrackParseFailure(message: "文件在读取过程中发生了变化，请重新选择")
            }
            return .success(
                ParsedTrack(
                    points: selectedPoints,
                    totalValidPoints: totalValid,
                    timesUtcMillis: selectedTimes,
                    distancesFromStartMeters: selectedDistances
                )
            )
        } catch let error as TrackParseFailure {
            return .failure(error.message)
        } catch Utf8LineReadError.invalidUtf8 {
            return .failure("读取文件失败：不是有效的 UTF-8 文本")
        } catch {
            return .failure("读取文件失败：\(error.localizedDescription)")
        }
    }

    static func parse(data: Data) -> TrackParseResult {
        guard let text = String(data: data, encoding: .utf8) else {
            return .failure("读取文件失败：不是有效的 UTF-8 文本")
        }
        return parseText(text)
    }

    static func parseText(_ text: String) -> TrackParseResult {
        var headerFound = false
        var gnssValidIndex = -1
        var latitudeIndex = -1
        var longitudeIndex = -1
        var gnssTimeIndex = -1
        var utcTimeIndex = -1
        var localTimeIndex = -1
        var lastRequiredIndex = -1
        var characterCount = 0
        var allValidPoints: [GeoPoint] = []
        var allValidTimes: [Int64?] = []
        var allValidDistances: [Double] = []
        var cumulativeDistanceMeters = 0.0
        var previousValidPoint: GeoPoint?

        for rawLine in text.split(whereSeparator: { $0.isNewline }) {
            characterCount += rawLine.utf16.count + 1
            if characterCount > maxTextChars {
                return .failure("文件过大，无法加载（文本上限约 30 MB）")
            }
            var line = String(rawLine)
            if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)

            if !headerFound {
                guard line.hasPrefix("record_index,") else { continue }
                let header = line.split(separator: ",", omittingEmptySubsequences: false)
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                guard let validIndex = header.firstIndex(of: "gnss_valid"),
                      let latIndex = header.firstIndex(of: "latitude_deg"),
                      let lonIndex = header.firstIndex(of: "longitude_deg") else {
                    return .failure("记录表头缺少必要字段（需要 gnss_valid、latitude_deg、longitude_deg）")
                }
                gnssValidIndex = validIndex
                latitudeIndex = latIndex
                longitudeIndex = lonIndex
                gnssTimeIndex = header.firstIndex(of: "gnss_time_utc") ?? -1
                utcTimeIndex = header.firstIndex(of: "utc_time") ?? -1
                localTimeIndex = header.firstIndex(of: "local_time") ?? -1
                lastRequiredIndex = max(validIndex, max(latIndex, lonIndex))
                headerFound = true
                continue
            }

            if line.isEmpty { continue }
            if line.hasPrefix("#") { break }
            let cells = line.split(separator: ",", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard cells.count > lastRequiredIndex else { continue }
            guard cells[gnssValidIndex] == "1" else { continue }
            guard let latitude = Double(cells[latitudeIndex]),
                  let longitude = Double(cells[longitudeIndex]) else { continue }
            let point = GeoPoint(latitude: latitude, longitude: longitude)
            guard point.isPlottable else { continue }

            if let previous = previousValidPoint {
                cumulativeDistanceMeters += CoordinateConverter.distanceMeters(from: previous, to: point)
            }
            previousValidPoint = point
            allValidPoints.append(point)
            allValidTimes.append(
                timeAt(cells, gnssTimeIndex) ??
                    timeAt(cells, utcTimeIndex) ??
                    timeAt(cells, localTimeIndex)
            )
            allValidDistances.append(cumulativeDistanceMeters)
        }

        guard headerFound else {
            return .failure("未找到有效的途迹 TXT 表头，请选择由途迹保存的轨迹文件")
        }
        guard allValidPoints.count >= 2 else {
            return .failure("文件中没有足够的有效 GNSS 轨迹点（至少需要 2 个）")
        }

        let displayedIndices: [Int]
        if allValidPoints.count > maxDisplayPoints {
            let step = Double(allValidPoints.count - 1) / Double(maxDisplayPoints - 1)
            displayedIndices = (0..<maxDisplayPoints).map { index in
                let candidate = Int((Double(index) * step).rounded())
                return min(max(candidate, 0), allValidPoints.count - 1)
            }
        } else {
            displayedIndices = Array(allValidPoints.indices)
        }

        return .success(
            ParsedTrack(
                points: displayedIndices.map { allValidPoints[$0] },
                totalValidPoints: allValidPoints.count,
                timesUtcMillis: displayedIndices.map { allValidTimes[$0] },
                distancesFromStartMeters: displayedIndices.map { allValidDistances[$0] }
            )
        )
    }

    private static func normalizedLine(_ rawLine: String) -> String {
        var line = rawLine
        if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
        return line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readHeader(_ reader: Utf8LineReader) throws -> ColumnIndices {
        while let rawLine = try reader.nextLine() {
            let line = normalizedLine(rawLine)
            guard line.hasPrefix("record_index,") else { continue }
            let header = line.split(separator: ",", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let validIndex = header.firstIndex(of: "gnss_valid"),
                  let latIndex = header.firstIndex(of: "latitude_deg"),
                  let lonIndex = header.firstIndex(of: "longitude_deg") else {
                throw TrackParseFailure(message: "记录表头缺少必要字段（需要 gnss_valid、latitude_deg、longitude_deg）")
            }
            return ColumnIndices(
                gnssValid: validIndex,
                latitude: latIndex,
                longitude: lonIndex,
                gnssTime: header.firstIndex(of: "gnss_time_utc") ?? -1,
                utcTime: header.firstIndex(of: "utc_time") ?? -1,
                localTime: header.firstIndex(of: "local_time") ?? -1,
                lastRequired: max(validIndex, max(latIndex, lonIndex))
            )
        }
        throw TrackParseFailure(message: "未找到有效的途迹 TXT 表头，请选择由途迹保存的轨迹文件")
    }

    private static func countValidRows(url: URL) throws -> Int {
        let reader = try Utf8LineReader(url: url)
        let columns = try readHeader(reader)
        var totalValid = 0
        while let rawLine = try reader.nextLine() {
            let line = normalizedLine(rawLine)
            if line.isEmpty { continue }
            if line.hasPrefix("#") { break }
            if parseValidRow(line, columns: columns) != nil { totalValid += 1 }
        }
        guard totalValid >= 2 else {
            throw TrackParseFailure(message: "文件中没有足够的有效 GNSS 轨迹点（至少需要 2 个）")
        }
        return totalValid
    }

    private static func parseValidRow(
        _ line: String,
        columns: ColumnIndices
    ) -> (point: GeoPoint, timeUtcMillis: Int64?)? {
        let cells = line.split(separator: ",", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
        guard cells.count > columns.lastRequired else { return nil }
        guard cells[columns.gnssValid] == "1" else { return nil }
        guard let latitude = Double(cells[columns.latitude]),
              let longitude = Double(cells[columns.longitude]) else { return nil }
        let point = GeoPoint(latitude: latitude, longitude: longitude)
        guard point.isPlottable else { return nil }
        return (
            point,
            timeAt(cells, columns.gnssTime)
                ?? timeAt(cells, columns.utcTime)
                ?? timeAt(cells, columns.localTime)
        )
    }

    private static func displayedIndices(_ total: Int) -> [Int] {
        if total <= maxDisplayPoints { return Array(0..<total) }
        let step = Double(total - 1) / Double(maxDisplayPoints - 1)
        return (0..<maxDisplayPoints).map { index in
            let candidate = Int((Double(index) * step).rounded())
            return min(max(candidate, 0), total - 1)
        }
    }

    private static func timeAt(_ cells: [String], _ index: Int) -> Int64? {
        guard index >= 0, index < cells.count else { return nil }
        return TimeFormat.parseIsoMillis(cells[index])
    }
}
