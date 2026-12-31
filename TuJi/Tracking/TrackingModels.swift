import Foundation

/// Freshness thresholds shared by the live UI and the TXT writer.
let gnssValidWindowMillis: Int64 = 5_000
let imuValidWindowMillis: Int64 = 1_500
/// Fallback attitude is only valid when accel and magnetometer samples are no more than this apart.
let imuSourceFreshWindowMillis: Int64 = 500

struct Quaternion: Equatable {
    let w: Double
    let x: Double
    let y: Double
    let z: Double
}

enum ImuSource: String {
    case coreMotion = "core_motion"
    case accelerometerMagnetometer = "accel_magnetometer"

    var logValue: String { rawValue }

    var shortLabel: String {
        switch self {
        case .coreMotion: return "CoreMotion"
        case .accelerometerMagnetometer: return "加速度+磁力计"
        }
    }
}

/// One accepted CoreLocation fix. Position fields stay in raw WGS84; GCJ-02 is produced only for the map.
struct GnssFix: Equatable {
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double?
    let speedMetersPerSecond: Double?
    let bearingDegrees: Double?
    let accuracyMeters: Double?
    let satellitesUsedInFix: Int?
    let provider: String
    let timeUtcMillis: Int64
    /// Monotonic receive time (ProcessInfo.systemUptime), used only for freshness checks.
    let elapsedUptimeSeconds: Double

    var isPlottable: Bool {
        latitude.isFinite && longitude.isFinite &&
            (-90.0...90.0).contains(latitude) &&
            (-180.0...180.0).contains(longitude) &&
            !(latitude == 0.0 && longitude == 0.0)
    }
}

struct SatelliteInfo: Equatable {
    let usedInFix: Int
    let visible: Int?
}

struct Attitude: Equatable {
    let pitchDegrees: Double
    let rollDegrees: Double
    let yawMagneticDegrees: Double
    let quaternion: Quaternion?
    let source: ImuSource
    let sensorAccuracy: Int
    /// Monotonic receive time of the CoreMotion sample.
    let elapsedUptimeSeconds: Double
}

struct ImuDisplay: Equatable {
    let pitchDegrees: Double
    let rollDegrees: Double
    let yawMagneticDegrees: Double
    let yawTrueDegrees: Double?
    let declinationDegrees: Double?
    let source: ImuSource
    let accuracy: Int
    let ageMillis: Int64
}

/// A finished TXT file. `id` makes each stop event distinct for the "saved" sheet.
struct RecordingSummary: Identifiable, Equatable {
    let id: UUID
    let fileURL: URL
    let rowCount: Int64
    let durationMillis: Int64
    let sizeBytes: Int64

    var fileName: String { fileURL.lastPathComponent }
}

struct RecordedFile: Identifiable, Hashable {
    let fileURL: URL
    let name: String
    let modified: Date
    let sizeBytes: Int64

    var id: URL { fileURL }
}

struct LogMetadata {
    let appVersion: String
    let device: String
    let systemVersion: String
    let startedUtcMillis: Int64
    let logIntervalMillis: Int64
}

struct LogSample {
    let recordIndex: Int64
    let wallTimeMillis: Int64
    let elapsedMillis: Int64
    let saveIntervalMillis: Int64
    let gnssValid: Bool
    let gnssAgeMillis: Int64?
    let gnss: GnssFix?
    let satellites: SatelliteInfo?
    let imuValid: Bool
    let imuAgeMillis: Int64?
    let attitude: Attitude?
    let accelX: Double?
    let accelY: Double?
    let accelZ: Double?
    let gyroX: Double?
    let gyroY: Double?
    let gyroZ: Double?
    let declinationDegrees: Double?
    let yawTrueDegrees: Double?
}

/// A parsed historical track together with its timeline mapping. Points stay raw WGS84.
struct LoadedTrack: Identifiable {
    let id = UUID()
    let fileName: String
    let points: [GeoPoint]
    let timeline: TrackTimeline
    let totalValidPoints: Int
}
