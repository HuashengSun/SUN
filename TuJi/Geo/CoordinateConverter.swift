import Foundation

/// A latitude/longitude pair in decimal degrees. Logs always keep these as raw WGS84 values.
struct GeoPoint: Equatable {
    let latitude: Double
    let longitude: Double

    var isPlottable: Bool {
        latitude.isFinite && longitude.isFinite &&
            (-90.0...90.0).contains(latitude) &&
            (-180.0...180.0).contains(longitude) &&
            !(latitude == 0.0 && longitude == 0.0)
    }
}

/// WGS84 -> GCJ-02, used only when drawing on the AMap page (mainland China).
enum CoordinateConverter {
    private static let semiMajorAxis = 6_378_245.0
    private static let ee = 0.006_693_421_622_965_943_23
    private static let earthRadiusMeters = 6_371_000.0

    static func outOfChina(latitude: Double, longitude: Double) -> Bool {
        longitude < 72.004 || longitude > 137.8347 || latitude < 0.8293 || latitude > 55.8271
    }

    static func wgs84ToGcj02(latitude: Double, longitude: Double) -> GeoPoint {
        guard latitude.isFinite, longitude.isFinite else { return GeoPoint(latitude: latitude, longitude: longitude) }
        if outOfChina(latitude: latitude, longitude: longitude) {
            return GeoPoint(latitude: latitude, longitude: longitude)
        }
        var dLat = transformLatitude(longitude - 105.0, latitude - 35.0)
        var dLon = transformLongitude(longitude - 105.0, latitude - 35.0)
        let radLat = latitude / 180.0 * Double.pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((semiMajorAxis * (1.0 - ee)) / (magic * sqrtMagic) * Double.pi)
        dLon = (dLon * 180.0) / (semiMajorAxis / sqrtMagic * cos(radLat) * Double.pi)
        return GeoPoint(latitude: latitude + dLat, longitude: longitude + dLon)
    }

    /// Great-circle distance in metres (haversine), used for track thinning and cumulative distances.
    static func distanceMeters(from: GeoPoint, to: GeoPoint) -> Double {
        let lat1 = from.latitude * Double.pi / 180.0
        let lat2 = to.latitude * Double.pi / 180.0
        let dLat = lat2 - lat1
        let dLon = (to.longitude - from.longitude) * Double.pi / 180.0
        let a = sin(dLat / 2.0) * sin(dLat / 2.0) +
            cos(lat1) * cos(lat2) * sin(dLon / 2.0) * sin(dLon / 2.0)
        return 2.0 * earthRadiusMeters * asin(min(1.0, sqrt(a)))
    }

    private static func transformLatitude(_ x: Double, _ y: Double) -> Double {
        var result = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        result += (20.0 * sin(y * Double.pi) + 40.0 * sin(y / 3.0 * Double.pi)) * 2.0 / 3.0
        result += (160.0 * sin(y / 12.0 * Double.pi) + 320.0 * sin(y * Double.pi / 30.0)) * 2.0 / 3.0
        return result
    }

    private static func transformLongitude(_ x: Double, _ y: Double) -> Double {
        var result = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        result += (20.0 * sin(x * Double.pi) + 40.0 * sin(x / 3.0 * Double.pi)) * 2.0 / 3.0
        result += (150.0 * sin(x / 12.0 * Double.pi) + 300.0 * sin(x / 30.0 * Double.pi)) * 2.0 / 3.0
        return result
    }
}
