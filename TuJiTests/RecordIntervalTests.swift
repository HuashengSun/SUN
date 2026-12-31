import Foundation
import XCTest
@testable import TuJi

final class RecordIntervalTests: XCTestCase {
    func testOptionsAndLabels() {
        XCTAssertEqual(RecordInterval.options, [200, 500, 1_000, 2_000, 5_000, 10_000])
        XCTAssertEqual(RecordInterval.secondsLabel(200), "0.2")
        XCTAssertEqual(RecordInterval.secondsLabel(500), "0.5")
        XCTAssertEqual(RecordInterval.secondsLabel(1_000), "1")
        XCTAssertEqual(RecordInterval.secondsLabel(10_000), "10")
        XCTAssertEqual(RecordInterval.frequencyLabel(200), "5")
        XCTAssertEqual(RecordInterval.frequencyLabel(500), "2")
        XCTAssertEqual(RecordInterval.frequencyLabel(1_000), "1")
        XCTAssertEqual(RecordInterval.frequencyLabel(2_000), "0.5")
        XCTAssertEqual(RecordInterval.frequencyLabel(5_000), "0.2")
        XCTAssertEqual(RecordInterval.frequencyLabel(10_000), "0.1")
        XCTAssertEqual(RecordInterval.label(200), "每 0.2 秒")
        XCTAssertEqual(RecordInterval.dialogLabel(200), "每 0.2 秒（约 5 Hz）")
    }

    func testUnknownValuesFallBackToDefault() {
        XCTAssertEqual(RecordInterval.sanitize(123), 1_000)
        XCTAssertEqual(RecordInterval.sanitize(0), 1_000)
        XCTAssertEqual(RecordInterval.sanitize(10_000), 10_000)
        XCTAssertEqual(RecordInterval.defaultMillis, 1_000)
    }

    func testPersistenceRoundTrip() {
        let suiteName = "TuJiTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(RecordInterval.storedMillis(defaults: defaults), 1_000)
        RecordInterval.persist(200, defaults: defaults)
        XCTAssertEqual(RecordInterval.storedMillis(defaults: defaults), 200)
        RecordInterval.persist(7_777, defaults: defaults)
        XCTAssertEqual(RecordInterval.storedMillis(defaults: defaults), 1_000)
    }
}
