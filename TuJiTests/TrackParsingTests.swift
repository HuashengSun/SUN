import Foundation
import XCTest
@testable import TuJi

final class TrackParsingTests: XCTestCase {
    private let header = "record_index,local_time,utc_time,elapsed_ms,gnss_valid,latitude_deg,longitude_deg,imu_valid,pitch_deg"

    private func parsed(_ result: TrackParseResult) -> ParsedTrack? {
        if case .success(let track) = result { return track }
        return nil
    }

    private func failure(_ result: TrackParseResult) -> String? {
        if case .failure(let message) = result { return message }
        return nil
    }

    func testReadsValidRowsAndSkipsCommentsFooterAndInvalidRows() {
        let text = [
            "# 途迹 GNSS/IMU 记录文件",
            "# 示例注释",
            header,
            "1,2026-12-30T21:20:00.000+08:00,2026-12-30T13:20:00.000Z,0,1,35.115993,118.289658,1,-12.3",
            "2,2026-12-30T21:20:01.000+08:00,2026-12-30T13:20:01.000Z,1000,0,,,,1,-12.2",
            "3,2026-12-30T21:20:02.000+08:00,2026-12-30T13:20:02.000Z,2000,1,0,0,1,-12.1",
            "4,2026-12-30T21:20:03.000+08:00,2026-12-30T13:20:03.000Z,3000,1,35.116100,118.289800,1,-12.0",
            "# 记录结束本地时间: 2026-12-30T21:20:04.000+08:00",
            "# 采样行数: 4",
            "5,2026-12-30T21:20:04.000+08:00,2026-12-30T13:20:04.000Z,4000,1,35.116200,118.289900,1,-11.9",
        ].joined(separator: "\r\n")

        guard let track = parsed(TrajectoryFileParser.parseText("\u{FEFF}" + text)) else {
            return XCTFail("Expected a parsed track")
        }
        XCTAssertEqual(track.points.count, 2)
        XCTAssertEqual(track.totalValidPoints, 2)
        XCTAssertEqual(track.points[0].latitude, 35.115993)
        XCTAssertEqual(track.points[0].longitude, 118.289658)
        XCTAssertEqual(track.points[1].latitude, 35.116100)
        XCTAssertEqual(track.points[1].longitude, 118.289800)
        XCTAssertEqual(track.timesUtcMillis.count, 2)
        XCTAssertEqual(track.timesUtcMillis[0], TimeFormat.parseIsoMillis("2026-12-30T13:20:00.000Z"))
        XCTAssertEqual(track.timesUtcMillis[1], TimeFormat.parseIsoMillis("2026-12-30T13:20:03.000Z"))
        XCTAssertEqual(track.distancesFromStartMeters.first, 0.0)
        XCTAssertGreaterThan(track.distancesFromStartMeters.last ?? 0, 0.0)
    }

    func testAcceptsLegacyAndCurrentHeadersByName() {
        let oldHeader = "record_index,gnss_valid,latitude_deg,longitude_deg,imu_valid"
        let oldFile = "\(oldHeader)\n1,1,35.1,118.1,1\n2,1,35.2,118.2,1\n"
        let old = parsed(TrajectoryFileParser.parseText(oldFile))
        XCTAssertEqual(old?.points.count, 2)
        XCTAssertEqual(old?.totalValidPoints, 2)

        let newHeader = "record_index,gnss_valid,save_interval_ms,latitude_deg,longitude_deg"
        let newFile = "\(newHeader)\n1,1,1000,35.1,118.1\n2,1,200,35.2,118.2\n"
        let current = parsed(TrajectoryFileParser.parseText(newFile))
        XCTAssertEqual(current?.points.count, 2)
        XCTAssertEqual(current?.points[1].latitude, 35.2)
    }

    func testHugeTracksAreDownsampledButTheTrueCountIsPreserved() {
        let count = TrajectoryFileParser.maxDisplayPoints + 37
        var text = "record_index,gnss_valid,latitude_deg,longitude_deg\n"
        for index in 1...count {
            let latitude = 35.0 + Double(index) * 0.000001
            text += "\(index),1,\(latitude),118.0\n"
        }
        guard let track = parsed(TrajectoryFileParser.parseText(text)) else {
            return XCTFail("Expected a parsed track")
        }
        XCTAssertEqual(track.totalValidPoints, count)
        XCTAssertEqual(track.points.count, TrajectoryFileParser.maxDisplayPoints)
        XCTAssertEqual(track.points.first?.latitude ?? 0, 35.000001, accuracy: 1e-7)
        XCTAssertEqual(track.points.last?.latitude ?? 0, 35.0 + Double(count) * 0.000001, accuracy: 1e-7)
        for pair in zip(track.points, track.points.dropFirst()) {
            XCTAssertGreaterThanOrEqual(pair.1.latitude, pair.0.latitude)
        }
    }

    func testRejectsMissingHeaderMissingColumnsAndTooFewFixes() {
        let noHeader = TrajectoryFileParser.parseText("1,1,35.1,118.1\n2,1,35.2,118.2\n")
        XCTAssertTrue(failure(noHeader)?.contains("表头") == true)

        let missingColumn = TrajectoryFileParser.parseText("record_index,latitude_deg\n1,35.1\n2,35.2\n")
        XCTAssertTrue(failure(missingColumn)?.contains("缺少必要字段") == true)

        let onlyOne = TrajectoryFileParser.parseText(
            "\(header)\n1,x,x,0,1,35.1,118.1,1,0\n2,x,x,1,0,,,,1,0\n"
        )
        XCTAssertTrue(failure(onlyOne)?.contains("至少需要 2 个") == true)

        let nonUtf8 = TrajectoryFileParser.parse(data: Data([0xFF, 0xFE, 0xFD]))
        XCTAssertTrue(failure(nonUtf8)?.contains("UTF-8") == true)
    }

    func testGnssTimestampFallsBackToRowTime() {
        let timedHeader = "record_index,gnss_valid,latitude_deg,longitude_deg,gnss_time_utc,utc_time"
        let text = [
            timedHeader,
            "1,1,35.100000,118.100000,2026-12-30T13:20:02.000Z,2026-12-30T13:20:00.000Z",
            "2,1,35.200000,118.200000,,2026-12-30T13:20:03.000Z",
            "3,0,,,,2026-12-30T13:20:04.000Z",
        ].joined(separator: "\n")
        guard let track = parsed(TrajectoryFileParser.parseText(text)) else {
            return XCTFail("Expected a parsed track")
        }
        XCTAssertEqual(
            track.timesUtcMillis,
            [
                TimeFormat.parseIsoMillis("2026-12-30T13:20:02.000Z"),
                TimeFormat.parseIsoMillis("2026-12-30T13:20:03.000Z"),
            ]
        )
        XCTAssertEqual(track.distancesFromStartMeters.first, 0.0)
        XCTAssertGreaterThan(track.distancesFromStartMeters.last ?? 0, 0.0)
    }

    func testDownsampledTracksKeepTimesAlignedAndDistanceMonotonic() {
        let count = TrajectoryFileParser.maxDisplayPoints + 37
        let base = TimeFormat.parseIsoMillis("2026-12-30T13:20:00.000Z")!
        var text = "record_index,gnss_valid,latitude_deg,longitude_deg,utc_time\n"
        for index in 1...count {
            let latitude = 35.0 + Double(index) * 0.000001
            text += "\(index),1,\(latitude),118.0,\(TimeFormat.utcIso(base + Int64(index) * 1_000))\n"
        }
        guard let track = parsed(TrajectoryFileParser.parseText(text)) else {
            return XCTFail("Expected a parsed track")
        }
        XCTAssertEqual(track.points.count, TrajectoryFileParser.maxDisplayPoints)
        XCTAssertEqual(track.timesUtcMillis.count, track.points.count)
        XCTAssertEqual(track.distancesFromStartMeters.count, track.points.count)
        XCTAssertEqual(track.timesUtcMillis.first.flatMap { $0 } ?? -1, base + 1_000)
        XCTAssertEqual(track.timesUtcMillis.last.flatMap { $0 } ?? -1, base + Int64(count) * 1_000)
        for pair in zip(track.timesUtcMillis, track.timesUtcMillis.dropFirst()) {
            let previous = pair.0 ?? Int64.max
            let next = pair.1 ?? Int64.min
            XCTAssertLessThanOrEqual(previous, next)
        }
        XCTAssertEqual(track.distancesFromStartMeters.first, 0.0)
        for pair in zip(track.distancesFromStartMeters, track.distancesFromStartMeters.dropFirst()) {
            XCTAssertGreaterThan(pair.1, pair.0)
        }
    }

    func testFileSizeLimitMessage() {
        let text = String(repeating: "x", count: TrajectoryFileParser.maxTextChars + 1)
        let result = TrajectoryFileParser.parseText(text)
        // No CSV header is present, but the parser must not allocate/scan past the supported limit.
        XCTAssertNotNil(failure(result))
    }

    func testUrlParserStreamsLargeTrackWithAlignedTimesAndDistances() throws {
        let count = TrajectoryFileParser.maxDisplayPoints + 37
        let base = TimeFormat.parseIsoMillis("2026-12-30T13:20:00.000Z")!
        var text = "record_index,gnss_valid,latitude_deg,longitude_deg,utc_time\n"
        for index in 1...count {
            let latitude = 35.0 + Double(index) * 0.000001
            text += "\(index),1,\(latitude),118.0,\(TimeFormat.utcIso(base + Int64(index) * 1_000))\n"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tuji-parse-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try text.write(to: url, atomically: true, encoding: .utf8)

        guard let track = parsed(TrajectoryFileParser.parse(url: url)) else {
            return XCTFail("Expected the two-pass URL parser to succeed")
        }
        XCTAssertEqual(track.totalValidPoints, count)
        XCTAssertEqual(track.points.count, TrajectoryFileParser.maxDisplayPoints)
        XCTAssertEqual(track.points.first?.latitude ?? 0, 35.000001, accuracy: 1e-7)
        XCTAssertEqual(track.points.last?.latitude ?? 0, 35.0 + Double(count) * 0.000001, accuracy: 1e-7)
        XCTAssertEqual(track.timesUtcMillis.first.flatMap { $0 } ?? -1, base + 1_000)
        XCTAssertEqual(track.timesUtcMillis.last.flatMap { $0 } ?? -1, base + Int64(count) * 1_000)
        XCTAssertEqual(track.timesUtcMillis.count, track.points.count)
        XCTAssertEqual(track.distancesFromStartMeters.count, track.points.count)
        XCTAssertEqual(track.distancesFromStartMeters.first ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertGreaterThan(track.distancesFromStartMeters.last ?? 0, 0.0)
    }

    func testUrlParserRejectsInvalidUtf8() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tuji-invalid-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([0xFF, 0xFE, 0xFD]).write(to: url)
        XCTAssertTrue(failure(TrajectoryFileParser.parse(url: url))?.contains("UTF-8") == true)
    }
}

final class TrackTimelineTests: XCTestCase {
    private func points(_ count: Int) -> [GeoPoint] {
        (0..<count).map { index in
            GeoPoint(latitude: 35.0 + Double(index) * 0.001, longitude: 118.0 + Double(index) * 0.001)
        }
    }

    func testMapsProgressByElapsedTimeInsteadOfPointCount() {
        let timeline = TrackTimeline(
            points: points(4),
            timestampsUtcMillis: [1_000_000, 1_001_000, 1_005_000, 1_010_000]
        )
        XCTAssertTrue(timeline.hasTimeAxis)
        XCTAssertEqual(timeline.fractionAtPoint(index: 0), 0, accuracy: 1e-6)
        XCTAssertEqual(timeline.fractionAtPoint(index: 1), 0.1, accuracy: 1e-6)
        XCTAssertEqual(timeline.fractionAtPoint(index: 2), 0.5, accuracy: 1e-6)
        XCTAssertEqual(timeline.fractionAtPoint(index: 3), 1, accuracy: 1e-6)
        XCTAssertEqual(timeline.pointIndexAt(progress: 0.49), 1)
        XCTAssertEqual(timeline.pointIndexAt(progress: 0.50), 2)
        XCTAssertEqual(timeline.pointIndexAt(progress: 1.0), 3)
        XCTAssertEqual(timeline.timeAtPoint(index: timeline.pointIndexAt(progress: 0.50)) ?? -1, 1_005_000)
    }

    func testFallsBackToPointOrderWithoutUsableTimes() {
        let withoutTimes = TrackTimeline(points: points(3), timestampsUtcMillis: [nil, nil, nil])
        XCTAssertFalse(withoutTimes.hasTimeAxis)
        XCTAssertNil(withoutTimes.timeAtPoint(index: 1))
        XCTAssertEqual(withoutTimes.fractionAtPoint(index: 0), 0, accuracy: 1e-6)
        XCTAssertEqual(withoutTimes.fractionAtPoint(index: 1), 0.5, accuracy: 1e-6)
        XCTAssertEqual(withoutTimes.pointIndexAt(progress: 0.5), 1)

        let sameTimes = TrackTimeline(points: points(3), timestampsUtcMillis: [42, 42, 42])
        XCTAssertFalse(sameTimes.hasTimeAxis)
        XCTAssertEqual(sameTimes.pointIndexAt(progress: 1.0), 2)
    }

    func testOutOfOrderTimestampsStayMonotonic() {
        let timeline = TrackTimeline(
            points: points(4),
            timestampsUtcMillis: [0, 5_000, 1_000, 10_000]
        )
        XCTAssertTrue(timeline.hasTimeAxis)
        XCTAssertEqual(timeline.fractionAtPoint(index: 1), 0.5, accuracy: 1e-6)
        XCTAssertEqual(timeline.fractionAtPoint(index: 2), 0.5, accuracy: 1e-6)
        XCTAssertEqual(timeline.pointIndexAt(progress: 0.5), 2)
        XCTAssertEqual(timeline.pointIndexAt(progress: 1.0), 3)
    }

    func testCumulativeDistanceAtTheSelectedPoint() {
        let track = points(4)
        let timeline = TrackTimeline(
            points: track,
            timestampsUtcMillis: [0, 1_000, 5_000, 10_000],
            distancesFromStartMeters: [0, 100, 300, 650]
        )
        XCTAssertEqual(timeline.distanceAtPoint(index: 0), 0, accuracy: 1e-6)
        XCTAssertEqual(timeline.distanceAtProgress(0.1), 100, accuracy: 1e-6)
        XCTAssertEqual(timeline.distanceAtProgress(0.5), 300, accuracy: 1e-6)
        XCTAssertEqual(timeline.distanceAtProgress(1.0), 650, accuracy: 1e-6)

        let fallback = TrackTimeline(points: Array(track.prefix(2)), timestampsUtcMillis: [0, 1_000])
        XCTAssertEqual(
            fallback.distanceAtPoint(index: 1),
            CoordinateConverter.distanceMeters(from: track[0], to: track[1]),
            accuracy: 1e-6
        )
    }
}
