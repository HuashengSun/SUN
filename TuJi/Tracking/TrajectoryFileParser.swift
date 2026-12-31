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

/// Reads TXT files previously produced by TuJi (Android v1.0.0's 35-column files and the current
/// 36-column files are both supported). Columns are looked up by name, never by position.
///
/// Only rows with `gnss_valid=1` and a plottable WGS84 coordinate become track points. Very long
/// tracks are thinned uniformly to `maxDisplayPoints`; `totalValidPoints` still reports the truth.
enum TrajectoryFileParser {
    static let maxDisplayPoints = 5_000
    static let maxTextChars = 30_000_000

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

    private static func timeAt(_ cells: [String], _ index: Int) -> Int64? {
        guard index >= 0, index < cells.count else { return nil }
        return TimeFormat.parseIsoMillis(cells[index])
    }
}
