import Foundation
import XCTest
@testable import TuJi

final class CoordinateConverterTests: XCTestCase {
    func testMatchesPublishedGcj02ReferenceForBeijing() {
        let gcj = CoordinateConverter.wgs84ToGcj02(latitude: 39.915, longitude: 116.404)
        XCTAssertEqual(gcj.latitude, 39.91640428150164, accuracy: 1e-9)
        XCTAssertEqual(gcj.longitude, 116.41024449916938, accuracy: 1e-9)
    }

    func testConvertsLinyiAndShanghai() {
        let linyi = CoordinateConverter.wgs84ToGcj02(latitude: 35.115993, longitude: 118.289658)
        XCTAssertEqual(linyi.latitude, 35.115495179597644, accuracy: 1e-9)
        XCTAssertEqual(linyi.longitude, 118.29529657322321, accuracy: 1e-9)

        let shanghai = CoordinateConverter.wgs84ToGcj02(latitude: 31.230416, longitude: 121.473701)
        XCTAssertEqual(shanghai.latitude, 31.22847374224698, accuracy: 1e-9)
        XCTAssertEqual(shanghai.longitude, 121.47822405739267, accuracy: 1e-9)
    }

    func testOutsideChinaIsUnchanged() {
        let london = CoordinateConverter.wgs84ToGcj02(latitude: 51.507351, longitude: -0.127758)
        XCTAssertEqual(london.latitude, 51.507351)
        XCTAssertEqual(london.longitude, -0.127758)
        let tokyo = GeoPoint(latitude: 35.6762, longitude: 139.6503)
        XCTAssertTrue(CoordinateConverter.outOfChina(latitude: tokyo.latitude, longitude: tokyo.longitude))
        XCTAssertFalse(CoordinateConverter.outOfChina(latitude: 31.23, longitude: 121.47))
    }

    func testDistanceAndPlottableRules() {
        let origin = GeoPoint(latitude: 35.0, longitude: 118.0)
        XCTAssertEqual(CoordinateConverter.distanceMeters(from: origin, to: origin), 0.0, accuracy: 1e-9)
        let north = GeoPoint(latitude: 36.0, longitude: 118.0)
        XCTAssertEqual(CoordinateConverter.distanceMeters(from: origin, to: north), 111_195.0, accuracy: 250.0)

        XCTAssertFalse(GeoPoint(latitude: 0, longitude: 0).isPlottable)
        XCTAssertFalse(GeoPoint(latitude: 91, longitude: 10).isPlottable)
        XCTAssertFalse(GeoPoint(latitude: 10, longitude: 181).isPlottable)
        XCTAssertFalse(GeoPoint(latitude: .nan, longitude: 10).isPlottable)
        XCTAssertTrue(origin.isPlottable)
    }
}
