import Foundation
import XCTest
@testable import TuJi

final class LogFormatterTests: XCTestCase {
    private let zone = TimeZone(secondsFromGMT: 8 * 3_600)!
    private let wallMillis = TimeFormat.parseIsoMillis("2026-12-30T13:20:00.000Z")!

    private func makeSample(valid: Bool = true) -> LogSample {
        let fix = GnssFix(
            latitude: 35.115993,
            longitude: 118.289658,
            altitudeMeters: 42.6,
            speedMetersPerSecond: 3.24,
            bearingDegrees: 128.4,
            accuracyMeters: 3.2,
            satellitesUsedInFix: 9,
            provider: "corelocation",
            timeUtcMillis: TimeFormat.parseIsoMillis("2026-12-30T13:19:59.950Z")!,
            elapsedUptimeSeconds: 100.0
        )
        let attitude = Attitude(
            pitchDegrees: -12.4,
            rollDegrees: 4.8,
            yawMagneticDegrees: 128.4,
            quaternion: Quaternion(w: 1, x: 0, y: 0, z: 0),
            source: .coreMotion,
            sensorAccuracy: 3,
            elapsedUptimeSeconds: 100.0
        )
        return LogSample(
            recordIndex: 1,
            wallTimeMillis: wallMillis,
            elapsedMillis: 1_000,
            saveIntervalMillis: 200,
            gnssValid: valid,
            gnssAgeMillis: valid ? 50 : 6_000,
            gnss: fix,
            satellites: SatelliteInfo(usedInFix: 9, visible: 21),
            imuValid: valid,
            imuAgeMillis: valid ? 40 : 2_000,
            attitude: attitude,
            accelX: 0.0,
            accelY: 0.0,
            accelZ: 9.81,
            gyroX: 0.1,
            gyroY: -0.2,
            gyroZ: 0.3,
            declinationDegrees: -5.5,
            yawTrueDegrees: 122.9
        )
    }

    func testHeaderHasTheSame36ColumnsAsAndroid() {
        let meta = LogMetadata(
            appVersion: "1.0.0",
            device: "iPhone (test)",
            systemVersion: "iOS 16.0",
            startedUtcMillis: wallMillis,
            logIntervalMillis: 1_000
        )
        let header = LogFormatter.header(meta: meta, zone: zone)
        XCTAssertEqual(LogFormatter.columns.count, 36)
        XCTAssertEqual(header.split(separator: "\n").last.map(String.init) ?? "", LogFormatter.csvHeader)
        XCTAssertTrue(header.contains("# 系统: iOS 16.0"))
        XCTAssertTrue(header.contains("# 初始保存间隔: 每 1 秒（约 1 Hz）"))
        XCTAssertTrue(header.contains("# GNSS 来源: iOS CoreLocation"))
    }

    func testValidRowMatchesThe36ColumnContract() {
        let row = LogFormatter.row(sample: makeSample(), zone: zone)
        let cells = row.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let expected = [
            "1",
            "2026-12-30T21:20:00.000+08:00",
            "2026-12-30T13:20:00.000Z",
            "1000",
            "200",
            "1",
            "50",
            "corelocation",
            "35.11599300",
            "118.28965800",
            "42.600",
            "3.240",
            "128.40",
            "3.20",
            "9",
            "21",
            "2026-12-30T13:19:59.950Z",
            "1",
            "40",
            "-12.400",
            "4.800",
            "128.400",
            "122.900",
            "-5.500",
            "1.000000",
            "0.000000",
            "0.000000",
            "0.000000",
            "0.1000",
            "-0.2000",
            "0.3000",
            "0.0000",
            "0.0000",
            "9.8100",
            "core_motion",
            "3",
        ]
        XCTAssertEqual(cells.count, 36)
        XCTAssertEqual(cells, expected)
    }

    func testInvalidSectionsLeaveAllOfTheirDataFieldsBlank() {
        let row = LogFormatter.row(sample: makeSample(valid: false), zone: zone)
        let cells = row.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(cells.count, 36)
        XCTAssertEqual(cells[5], "0")
        XCTAssertEqual(cells[6], "6000")
        for index in 7...16 { XCTAssertEqual(cells[index], "", "GNSS cell \(index) should be blank") }
        XCTAssertEqual(cells[17], "0")
        XCTAssertEqual(cells[18], "2000")
        for index in 19...35 { XCTAssertEqual(cells[index], "", "IMU cell \(index) should be blank") }
    }

    func testNumberFormattingAndFooter() {
        XCTAssertEqual(LogFormatter.number(35.115993, decimals: 7), "35.1159930")
        XCTAssertEqual(LogFormatter.number(-1e-9, decimals: 8), "0.00000000")
        XCTAssertEqual(LogFormatter.number(nil, decimals: 3), "")
        XCTAssertEqual(LogFormatter.number(.infinity, decimals: 3), "")
        XCTAssertEqual(LogFormatter.number(.nan, decimals: 3), "")
        XCTAssertEqual(LogFormatter.number(1.236, decimals: 2), "1.24")

        let footer = LogFormatter.footer(
            endUtcMillis: wallMillis + 1_000,
            reason: "用户停止",
            durationMillis: 1_000,
            rows: 1,
            zone: zone
        )
        XCTAssertTrue(footer.contains("# 记录结束本地时间: 2026-12-30T21:20:01.000+08:00"))
        XCTAssertTrue(footer.contains("# 记录结束原因: 用户停止"))
        XCTAssertTrue(footer.contains("# 记录时长(ms): 1000"))
        XCTAssertTrue(footer.contains("# 采样行数: 1"))
    }

    func testWriterCreatesReadableUtf8FileAndFlushesRows() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TuJiWriter-\(UUID().uuidString)")
            .appendingPathExtension("txt")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: url) }

        let meta = LogMetadata(
            appVersion: "1.0.0",
            device: "iPhone (test)",
            systemVersion: "iOS 16.0",
            startedUtcMillis: wallMillis,
            logIntervalMillis: 1_000
        )
        let writer = try GnssLogWriter(fileURL: url, metadata: meta, zone: zone)
        try writer.append(makeSample(), zone: zone)
        try writer.finish(
            endUtcMillis: wallMillis + 1_000,
            reason: "用户停止",
            durationMillis: 1_000,
            zone: zone
        )
        XCTAssertEqual(writer.rowsWritten, 1)

        let text = try String(contentsOf: url, encoding: .utf8)
        let lines = text.split(separator: "\n")
        guard let headerLine = lines.firstIndex(of: Substring(LogFormatter.csvHeader)) else {
            XCTFail("CSV header not found")
            return
        }
        XCTAssertEqual(lines[headerLine + 1].split(separator: ",", omittingEmptySubsequences: false).count, 36)
        XCTAssertTrue(text.contains("# 采样行数: 1"))
    }

    func testTimeFormatDurationAndIsoParsing() {
        XCTAssertEqual(TimeFormat.utcIso(wallMillis), "2026-12-30T13:20:00.000Z")
        XCTAssertEqual(TimeFormat.duration(3_723_000), "01:02:03")
        XCTAssertEqual(TimeFormat.duration(-50), "00:00:00")
        XCTAssertEqual(TimeFormat.parseIsoMillis("2026-12-30T21:20:00.000+08:00") ?? -1, wallMillis)
        XCTAssertEqual(TimeFormat.parseIsoMillis("2026-12-30T13:20:00Z") ?? -1, wallMillis)
        XCTAssertNil(TimeFormat.parseIsoMillis("not a time"))
        XCTAssertNil(TimeFormat.parseIsoMillis(""))
    }
}
