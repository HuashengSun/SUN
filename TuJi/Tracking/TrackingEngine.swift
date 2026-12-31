import Combine
import CoreLocation
import CoreMotion
import Darwin
import Foundation
import UIKit

enum PendingAction {
    case monitor
    case record
}

enum PermissionAlertKind: String, Identifiable, Equatable {
    case preciseRequired
    case permissionDenied
    case locationServicesOff

    var id: String { rawValue }
}

/// Single source of truth for GNSS, IMU, TXT recording, file history, and historical playback.
///
/// CoreLocation, CoreMotion and the timer all deliver on the main thread. Sensor callbacks keep the
/// latest raw/attitude values at their native cadence; SwiftUI state is published at 10 Hz from the
/// timer (and immediately on a new GNSS fix). TXT rows use a separate cadence controlled by
/// `activeIntervalMillis`, with one immediate row when recording starts.
final class TrackingEngine: NSObject, ObservableObject {
    // MARK: Published state used by SwiftUI

    @Published private(set) var latestFix: GnssFix?
    @Published private(set) var gnssAgeMillis: Int64?
    @Published private(set) var gnssValid = false
    @Published private(set) var imu: ImuDisplay?
    @Published private(set) var imuValid = false
    @Published private(set) var sensorSource: ImuSource?

    @Published private(set) var recording = false
    @Published private(set) var durationMillis: Int64 = 0
    @Published private(set) var sampleCount: Int64 = 0
    @Published private(set) var currentFileName: String?
    @Published private(set) var activeIntervalMillis: Int64

    @Published private(set) var locationPermission = false
    @Published private(set) var locationServicesEnabled = true
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var precisionReduced = false

    @Published private(set) var liveTrack: [GeoPoint] = []
    @Published private(set) var savedSummary: RecordingSummary?
    @Published var errorMessage: String?
    @Published var permissionAlert: PermissionAlertKind?

    @Published private(set) var recordings: [RecordedFile] = []
    @Published private(set) var loadedTrack: LoadedTrack?
    @Published private(set) var loadedProgress: Double = 1.0
    @Published private(set) var isLoadingTrack = false

    // MARK: Private state

    private weak var mapBridge: MapBridge?
    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    private let repository = RecordingsRepository()
    private let defaults = UserDefaults.standard
    private let motionQueue = OperationQueue.main

    private var monitoring = false
    private var motionMonitoring = false
    private var locationUpdatesRunning = false
    private var headingUpdatesRunning = false
    private var backgroundTrackingEnabled = false
    private var timer: Timer?
    private var tickCounter = 0

    private var pendingAction: PendingAction?
    private var fallbackMode = false
    private var latestAttitude: Attitude?
    private var latestAccel: [Double]?
    private var latestGyro: [Double]?
    private var latestMag: [Double]?
    private var latestAccelUptime = 0.0
    private var latestGyroUptime = 0.0
    private var latestMagUptime = 0.0
    private var declinationDegrees: Double?

    private var writer: GnssLogWriter?
    private var writerTimeZone = TimeZone.current
    private var recordStartUptime = 0.0
    private var nextLogUptime = 0.0
    private var lastLoadedSentIndex = -1
    private var trackLoadGeneration = 0
    private var lastAcceptedLocationUptime = 0.0
    private var lastLocationRecoveryUptime = 0.0

    private let tickIntervalSeconds = 0.1
    private let trackMinimumDistanceMeters = 0.25
    // The map shows only the latest 10 fixes as a short visual tail; complete samples remain in TXT.
    private let maxTrackPoints = 10

    init(mapBridge: MapBridge) {
        self.mapBridge = mapBridge
        _activeIntervalMillis = Published(initialValue: RecordInterval.storedMillis())
        super.init()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.headingFilter = 1
        locationManager.headingOrientation = .portrait

        recordings = repository.listRecordings()
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: Derived display values

    var isRecording: Bool { recording }
    var isFineLocationReady: Bool { locationPermission && locationServicesEnabled }

    var headerStatusText: String {
        if recording { return "● 正在记录" }
        if !locationPermission { return "● 未授权定位" }
        if !locationServicesEnabled { return "● 定位已关闭" }
        return gnssValid ? "● 正在定位" : "● 等待定位"
    }

    var headerStatusIsWarning: Bool {
        !recording && (!locationPermission || !locationServicesEnabled)
    }

    var mapStatusText: String {
        if !locationPermission { return "定位权限未开启" }
        if !locationServicesEnabled { return "系统定位已关闭" }
        return "正在搜索卫星…"
    }

    // MARK: Monitoring lifecycle

    func startMonitoring() {
        guard !monitoring else {
            refreshLocationState()
            return
        }
        monitoring = true
        lastLocationRecoveryUptime = systemUptime()
        startMotionMonitoring()
        refreshLocationState()

        let newTimer = Timer(timeInterval: tickIntervalSeconds, repeats: true) { [weak self] _ in
            self?.onTick()
        }
        newTimer.tolerance = 0.02
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        updateDerived(nowUptime: systemUptime())
    }

    func stopMonitoring() {
        guard monitoring else { return }
        if recording { _ = stopRecording(reason: "服务结束") }
        timer?.invalidate()
        timer = nil
        monitoring = false
        stopMotionMonitoring()
        stopLocationUpdatesIfNeeded()
        updateDerived(nowUptime: systemUptime())
    }

    // MARK: Permissions

    /// Asks CoreLocation for a fresh initial fix after returning to the foreground. Calling
    /// `startUpdatingLocation()` while it is already running does not generate a new event, so the
    /// continuous subscription is restarted once. `requestLocation()` is deliberately not used:
    /// it is a one-shot request that stops location services and would break background recording.
    func requestFreshLocation() {
        guard monitoring, isFineLocationReady else { return }
        restartLocationUpdatesForFreshFix(now: systemUptime())
    }

    /// Restarts the continuous subscription without touching heading updates or background-mode
    /// settings. Stopping and starting again makes CoreLocation emit a new initial location event.
    private func restartLocationUpdatesForFreshFix(now: Double) {
        lastLocationRecoveryUptime = now
        guard locationUpdatesRunning else {
            startLocationUpdatesIfNeeded()
            return
        }
        locationManager.stopUpdatingLocation()
        locationUpdatesRunning = false
        startLocationUpdatesIfNeeded()
    }

    /// Called when a button needs location. If already precise, the action happens immediately.
    /// Otherwise the system prompt or a clear blocking alert is shown and the action is remembered.
    func beginLocationAccess(_ action: PendingAction) {
        pendingAction = action
        refreshLocationState()
        guard pendingAction != nil else { return }

        guard locationServicesEnabled else {
            permissionAlert = .locationServicesOff
            return
        }
        guard locationPermission else {
            switch authorizationStatus {
            case .notDetermined:
                locationManager.requestWhenInUseAuthorization()
            case .denied, .restricted:
                permissionAlert = .permissionDenied
            case .authorizedAlways, .authorizedWhenInUse:
                if precisionReduced {
                    permissionAlert = .preciseRequired
                } else {
                    permissionAlert = .permissionDenied
                }
            @unknown default:
                permissionAlert = .permissionDenied
            }
            return
        }
        fulfillPendingActionIfPossible()
    }

    /// Asks iOS for temporary full accuracy (the Info.plist defines the "Tracking" purpose key).
    func retryPreciseLocation() {
        guard authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse else {
            permissionAlert = .permissionDenied
            return
        }
        permissionAlert = nil
        locationManager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Tracking") { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshLocationState()
                if self.pendingAction != nil && !self.isFineLocationReady && self.precisionReduced {
                    self.permissionAlert = .preciseRequired
                }
            }
        }
    }

    func cancelPendingAction() {
        pendingAction = nil
        permissionAlert = nil
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    /// Re-reads permission, the system location switch, and accuracy authorization. Called on app
    /// foreground, every ~1 second by the timer, and by CoreLocation authorization callbacks.
    func refreshLocationState() {
        let servicesEnabled = CLLocationManager.locationServicesEnabled()
        let status = locationManager.authorizationStatus
        let authorized = status == .authorizedAlways || status == .authorizedWhenInUse
        let reduced = authorized && locationManager.accuracyAuthorization == .reducedAccuracy

        locationServicesEnabled = servicesEnabled
        authorizationStatus = status
        precisionReduced = reduced
        locationPermission = authorized && !reduced

        let fineReady = locationPermission && servicesEnabled
        if fineReady && monitoring {
            startLocationUpdatesIfNeeded()
        } else {
            stopLocationUpdatesIfNeeded()
            if backgroundTrackingEnabled { configureBackgroundTracking(false) }
        }

        if recording && !fineReady {
            _ = stopRecording(reason: "定位权限不可用")
        }
        if fineReady && pendingAction != nil {
            fulfillPendingActionIfPossible()
        }
    }

    private func fulfillPendingActionIfPossible() {
        guard let action = pendingAction, isFineLocationReady else { return }
        pendingAction = nil
        permissionAlert = nil
        switch action {
        case .monitor:
            startLocationUpdatesIfNeeded()
        case .record:
            startLocationUpdatesIfNeeded()
            startRecording()
        }
    }

    private func locationAuthorizationDidChange() {
        refreshLocationState()
        guard pendingAction != nil, !isFineLocationReady else { return }
        if !locationServicesEnabled {
            permissionAlert = .locationServicesOff
        } else if authorizationStatus == .denied || authorizationStatus == .restricted {
            permissionAlert = .permissionDenied
        } else if (authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways) && precisionReduced {
            permissionAlert = .preciseRequired
        }
    }

    private func startLocationUpdatesIfNeeded() {
        guard monitoring, isFineLocationReady else { return }
        if !locationUpdatesRunning {
            locationManager.startUpdatingLocation()
            locationUpdatesRunning = true
        }
        if !headingUpdatesRunning {
            locationManager.startUpdatingHeading()
            headingUpdatesRunning = true
        }
    }

    private func stopLocationUpdatesIfNeeded() {
        if locationUpdatesRunning {
            locationManager.stopUpdatingLocation()
            locationUpdatesRunning = false
        }
        if headingUpdatesRunning {
            locationManager.stopUpdatingHeading()
            headingUpdatesRunning = false
        }
    }

    private func configureBackgroundTracking(_ enabled: Bool) {
        guard backgroundTrackingEnabled != enabled else { return }
        locationManager.allowsBackgroundLocationUpdates = enabled
        locationManager.showsBackgroundLocationIndicator = enabled
        backgroundTrackingEnabled = enabled
    }

    // MARK: CoreLocation callbacks

    private func accept(_ location: CLLocation) {
        let now = systemUptime()
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        let point = GeoPoint(latitude: latitude, longitude: longitude)
        guard point.isPlottable else { return }
        lastAcceptedLocationUptime = now

        let altitude: Double?
        if location.verticalAccuracy >= 0, location.ellipsoidalAltitude.isFinite {
            altitude = location.ellipsoidalAltitude
        } else {
            altitude = nil
        }
        let speed = location.speed.isFinite && location.speed >= 0 ? location.speed : nil
        let bearing: Double?
        if location.course.isFinite && location.course >= 0 {
            bearing = AttitudeCalculator.normalizeHeading(location.course)
        } else {
            bearing = nil
        }
        let accuracy = location.horizontalAccuracy.isFinite && location.horizontalAccuracy >= 0
            ? location.horizontalAccuracy
            : nil

        let fix = GnssFix(
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitude,
            speedMetersPerSecond: speed,
            bearingDegrees: bearing,
            accuracyMeters: accuracy,
            // iOS exposes no public satellite-count API; the two TXT satellite columns stay blank.
            satellitesUsedInFix: nil,
            provider: "corelocation",
            timeUtcMillis: Int64((location.timestamp.timeIntervalSince1970 * 1_000.0).rounded()),
            elapsedUptimeSeconds: now
        )

        latestFix = fix
        appendTrackPoint(point)
        maybeAppendSampleIfDue(nowUptime: now)
        updateDerived(nowUptime: now)
    }

    private func appendTrackPoint(_ point: GeoPoint, force: Bool = false) {
        guard point.isPlottable else { return }
        if !force, let last = liveTrack.last,
           CoordinateConverter.distanceMeters(from: last, to: point) < trackMinimumDistanceMeters {
            return
        }
        var updated = liveTrack
        if updated.count >= maxTrackPoints {
            updated.removeFirst(updated.count - maxTrackPoints + 1)
        }
        updated.append(point)
        liveTrack = updated
    }

    // MARK: CoreMotion callbacks

    private func startMotionMonitoring() {
        guard !motionMonitoring else { return }
        motionMonitoring = true
        motionManager.deviceMotionUpdateInterval = 1.0 / 50.0
        motionManager.accelerometerUpdateInterval = 1.0 / 50.0
        motionManager.gyroUpdateInterval = 1.0 / 50.0
        motionManager.magnetometerUpdateInterval = 1.0 / 50.0

        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        if motionManager.isDeviceMotionAvailable, frames.contains(.xMagneticNorthZVertical) {
            fallbackMode = false
            sensorSource = .coreMotion
            motionManager.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: motionQueue) { [weak self] motion, _ in
                self?.handleDeviceMotion(motion)
            }
            startRawMotion()
        } else if motionManager.isAccelerometerAvailable, motionManager.isMagnetometerAvailable {
            fallbackMode = true
            sensorSource = .accelerometerMagnetometer
            startRawMotion()
            motionManager.startMagnetometerUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, self.monitoring, self.fallbackMode, let data else { return }
                self.latestMag = [
                    Double(data.magneticField.x),
                    Double(data.magneticField.y),
                    Double(data.magneticField.z),
                ]
                let now = self.systemUptime()
                self.latestMagUptime = now
                self.updateFallbackAttitude(nowUptime: now)
            }
        } else {
            fallbackMode = false
            sensorSource = nil
        }
    }

    private func startRawMotion() {
        if motionManager.isAccelerometerAvailable {
            motionManager.startAccelerometerUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, self.monitoring, let data else { return }
                // CoreMotion reports screen-up gravity as about -1 g on Z. Negate it so the TXT
                // raw-accelerometer columns keep the same sign semantics as the Android logs
                // (screen-up, at rest: accel_z ≈ +9.81 m/s²).
                let acceleration = [
                    -Double(data.acceleration.x) * 9.80665,
                    -Double(data.acceleration.y) * 9.80665,
                    -Double(data.acceleration.z) * 9.80665,
                ]
                let now = self.systemUptime()
                self.latestAccel = acceleration
                self.latestAccelUptime = now
                if self.fallbackMode { self.updateFallbackAttitude(nowUptime: now) }
            }
        }
        if motionManager.isGyroAvailable {
            motionManager.startGyroUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, self.monitoring, let data else { return }
                self.latestGyro = [
                    Double(data.rotationRate.x),
                    Double(data.rotationRate.y),
                    Double(data.rotationRate.z),
                ]
                self.latestGyroUptime = self.systemUptime()
            }
        }
    }

    private func stopMotionMonitoring() {
        guard motionMonitoring else { return }
        motionMonitoring = false
        if motionManager.isDeviceMotionActive { motionManager.stopDeviceMotionUpdates() }
        if motionManager.isAccelerometerActive { motionManager.stopAccelerometerUpdates() }
        if motionManager.isGyroActive { motionManager.stopGyroUpdates() }
        if motionManager.isMagnetometerActive { motionManager.stopMagnetometerUpdates() }
        latestAttitude = nil
        latestAccel = nil
        latestGyro = nil
        latestMag = nil
        latestAccelUptime = 0.0
        latestGyroUptime = 0.0
        latestMagUptime = 0.0
        fallbackMode = false
        sensorSource = nil
    }

    private func handleDeviceMotion(_ motion: CMDeviceMotion?) {
        guard monitoring, !fallbackMode, let motion else { return }
        let q = motion.attitude.quaternion
        guard let math = AttitudeCalculator.fromCoreMotionQuaternion(w: q.w, x: q.x, y: q.y, z: q.z) else { return }
        let now = systemUptime()
        latestAttitude = Attitude(
            pitchDegrees: math.euler.pitchDegrees,
            rollDegrees: math.euler.rollDegrees,
            yawMagneticDegrees: math.euler.azimuthDegrees,
            quaternion: math.quaternion,
            source: .coreMotion,
            sensorAccuracy: Self.accuracyCode(motion.magneticField.accuracy),
            elapsedUptimeSeconds: now
        )
        handleAttitudeUpdated(nowUptime: now)
    }

    private func updateFallbackAttitude(nowUptime: Double) {
        guard monitoring, fallbackMode, let accel = latestAccel, let mag = latestMag else { return }
        let accelUptime = latestAccelUptime
        let magUptime = latestMagUptime
        guard accelUptime > 0.0, magUptime > 0.0 else { return }
        let newestSourceUptime = max(accelUptime, magUptime)
        let maxSkew = Double(imuSourceFreshWindowMillis) / 1_000.0
        guard nowUptime >= accelUptime, nowUptime >= magUptime,
              nowUptime - accelUptime <= maxSkew,
              nowUptime - magUptime <= maxSkew else { return }
        // latestAccel already uses the Android sign convention (screen-up z ≈ +9.81 m/s²).
        guard let math = AttitudeCalculator.fromAccelMag(accel: accel, mag: mag) else { return }
        latestAttitude = Attitude(
            pitchDegrees: math.euler.pitchDegrees,
            rollDegrees: math.euler.rollDegrees,
            yawMagneticDegrees: math.euler.azimuthDegrees,
            quaternion: nil,
            source: .accelerometerMagnetometer,
            sensorAccuracy: 0,
            elapsedUptimeSeconds: newestSourceUptime
        )
        handleAttitudeUpdated(nowUptime: nowUptime)
    }

    private func handleAttitudeUpdated(nowUptime: Double) {
        // CoreMotion delivers attitude at 50 Hz. Keep that cadence for logging, but do not publish
        // SwiftUI state here: every @Published change invalidates ContentView and its map host, and
        // hundreds of updates per second starve WKWebView. onTick() publishes the latest attitude
        // at 10 Hz instead.
        maybeAppendSampleIfDue(nowUptime: nowUptime)
    }

    private static func accuracyCode(_ accuracy: CMMagneticFieldCalibrationAccuracy) -> Int {
        switch accuracy {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        case .uncalibrated: return 0
        @unknown default: return 0
        }
    }

    // MARK: Recording

    /// Starts a new TXT recording. Returns true only when the file was created and the first row
    /// was written. The caller is expected to have verified precise location authorization.
    @discardableResult
    func startRecording() -> Bool {
        if recording { return true }
        guard isFineLocationReady else {
            errorMessage = "尚未获得精确位置权限，无法开始记录"
            return false
        }

        let now = systemUptime()
        let nowEpoch = nowEpochMillis()
        let zone = TimeZone.current
        var createdURL: URL?
        var newWriter: GnssLogWriter?
        do {
            let url = try repository.createRecordingFile(nowMillis: nowEpoch, timeZone: zone)
            createdURL = url
            let metadata = makeLogMetadata(startedUtcMillis: nowEpoch, intervalMillis: activeIntervalMillis)
            newWriter = try GnssLogWriter(fileURL: url, metadata: metadata, zone: zone)
        } catch {
            if let createdURL { try? FileManager.default.removeItem(at: createdURL) }
            errorMessage = "无法创建记录文件：\(error.localizedDescription)"
            return false
        }
        guard let newWriter, let fileURL = createdURL else {
            errorMessage = "无法创建记录文件：存储不可用"
            return false
        }

        // A load that started before this recording must not later replace the live map with history.
        cancelPendingTrackLoad()
        // A new recording always exits historical playback and returns to the live track.
        if loadedTrack != nil || mapBridge?.isLoadedTrack == true {
            discardLoadedTrack()
            mapBridge?.exitLoadedTrack()
            mapBridge?.recenter()
        }

        writer = newWriter
        writerTimeZone = zone
        recordStartUptime = now
        nextLogUptime = now + Double(activeIntervalMillis) / 1_000.0
        sampleCount = 0
        durationMillis = 0
        recording = true
        currentFileName = fileURL.lastPathComponent
        liveTrack = []
        if let fix = latestFix, ageMillis(now: now, then: fix.elapsedUptimeSeconds) <= gnssValidWindowMillis {
            appendTrackPoint(GeoPoint(latitude: fix.latitude, longitude: fix.longitude), force: true)
        }

        startLocationUpdatesIfNeeded()
        configureBackgroundTracking(true)

        // Row 0 is an immediate snapshot, so stopping before one interval still leaves data.
        guard appendSample(nowUptime: now, nowEpoch: nowEpoch) else { return false }
        return recording
    }

    /// Finalises the TXT (footer + close) and stops background location. `reason` goes into the footer.
    @discardableResult
    func stopRecording(reason: String) -> RecordingSummary? {
        guard recording, let currentWriter = writer else { return nil }
        let now = systemUptime()
        let endEpoch = nowEpochMillis()
        let duration = max(0, ageMillis(now: now, then: recordStartUptime))
        var summary: RecordingSummary?

        do {
            try currentWriter.finish(
                endUtcMillis: endEpoch,
                reason: reason,
                durationMillis: duration,
                zone: writerTimeZone
            )
            let size = (try? currentWriter.fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
            summary = RecordingSummary(
                id: UUID(),
                fileURL: currentWriter.fileURL,
                rowCount: currentWriter.rowsWritten,
                durationMillis: duration,
                sizeBytes: size
            )
        } catch {
            currentWriter.close()
            errorMessage = "保存记录时写入失败：\(error.localizedDescription)"
        }

        writer = nil
        recording = false
        currentFileName = nil
        configureBackgroundTracking(false)
        refreshRecordings()
        if let summary {
            savedSummary = summary
        }
        updateDerived(nowUptime: systemUptime())
        return summary
    }

    func clearSavedSummary() {
        savedSummary = nil
    }

    func refreshRecordings() {
        recordings = repository.listRecordings()
    }

    @discardableResult
    func deleteRecording(_ file: RecordedFile) -> Bool {
        guard repository.delete(file.fileURL) else {
            errorMessage = "删除失败，请稍后重试"
            return false
        }
        refreshRecordings()
        return true
    }

    func updateSaveInterval(_ millis: Int64) {
        let safe = RecordInterval.sanitize(millis)
        guard safe != activeIntervalMillis else { return }
        activeIntervalMillis = safe
        RecordInterval.persist(safe, defaults: defaults)
        if recording {
            // Re-anchor the next write from this moment; already written rows keep their value.
            nextLogUptime = systemUptime() + Double(safe) / 1_000.0
        }
    }

    private func onTick() {
        tickCounter += 1
        if tickCounter % 10 == 0 {
            refreshLocationState()
        }
        let now = systemUptime()
        // If updates go quiet after a valid fix, restart the continuous subscription at most once
        // every 30 seconds. Do not churn the receiver before the first fix: an initial GNSS search
        // can legitimately take a while. `lastAcceptedLocationUptime > 0` requires that at least
        // one valid fix was received since monitoring started.
        if isFineLocationReady,
           lastAcceptedLocationUptime > 0,
           now - lastAcceptedLocationUptime >= 20.0,
           now - lastLocationRecoveryUptime >= 30.0 {
            restartLocationUpdatesForFreshFix(now: now)
        }
        maybeAppendSampleIfDue(nowUptime: now)
        updateDerived(nowUptime: now)
    }

    private func maybeAppendSampleIfDue(nowUptime: Double) {
        guard recording, nowUptime >= nextLogUptime else { return }
        if appendSample(nowUptime: nowUptime, nowEpoch: nowEpochMillis()) {
            // Re-read the clock AFTER the write. Using the pre-write timestamp made a slow append
            // look overdue on the next tick and could trigger catch-up rows.
            nextLogUptime = systemUptime() + Double(activeIntervalMillis) / 1_000.0
        }
    }

    @discardableResult
    private func appendSample(nowUptime: Double, nowEpoch: Int64) -> Bool {
        guard let currentWriter = writer else { return false }
        let sample = buildLogSample(nowUptime: nowUptime, nowEpoch: nowEpoch)
        do {
            try currentWriter.append(sample, zone: writerTimeZone)
            sampleCount += 1
            return true
        } catch {
            abortRecordingAfterWriteFailure(error)
            return false
        }
    }

    private func buildLogSample(nowUptime: Double, nowEpoch: Int64) -> LogSample {
        let fix = latestFix
        let fixAge = fix.map { ageMillis(now: nowUptime, then: $0.elapsedUptimeSeconds) }
        let gnssIsValid = fix != nil && fixAge != nil && fixAge! <= gnssValidWindowMillis
        let attitude = latestAttitude
        let imuAge = attitude.map { ageMillis(now: nowUptime, then: $0.elapsedUptimeSeconds) }
        let imuIsValid = attitude != nil && imuAge != nil && imuAge! <= imuValidWindowMillis
        let accelIsFresh = imuIsValid && isFresh(nowUptime: nowUptime, thenUptime: latestAccelUptime)
        let gyroIsFresh = imuIsValid && isFresh(nowUptime: nowUptime, thenUptime: latestGyroUptime)
        let yawTrue = imuIsValid ? declinationDegrees.map {
            AttitudeCalculator.normalizeHeading(attitude!.yawMagneticDegrees + $0)
        } : nil

        return LogSample(
            recordIndex: sampleCount + 1,
            wallTimeMillis: nowEpoch,
            elapsedMillis: max(0, ageMillis(now: nowUptime, then: recordStartUptime)),
            saveIntervalMillis: activeIntervalMillis,
            gnssValid: gnssIsValid,
            gnssAgeMillis: fixAge,
            gnss: gnssIsValid ? fix : nil,
            satellites: nil,
            imuValid: imuIsValid,
            imuAgeMillis: imuAge,
            attitude: imuIsValid ? attitude : nil,
            accelX: accelIsFresh ? latestAccel?[safe: 0] : nil,
            accelY: accelIsFresh ? latestAccel?[safe: 1] : nil,
            accelZ: accelIsFresh ? latestAccel?[safe: 2] : nil,
            gyroX: gyroIsFresh ? latestGyro?[safe: 0] : nil,
            gyroY: gyroIsFresh ? latestGyro?[safe: 1] : nil,
            gyroZ: gyroIsFresh ? latestGyro?[safe: 2] : nil,
            declinationDegrees: imuIsValid ? declinationDegrees : nil,
            yawTrueDegrees: yawTrue
        )
    }

    private func abortRecordingAfterWriteFailure(_ error: Error) {
        let now = systemUptime()
        let epoch = nowEpochMillis()
        let duration = max(0, ageMillis(now: now, then: recordStartUptime))
        if let currentWriter = writer {
            try? currentWriter.finish(
                endUtcMillis: epoch,
                reason: "写入失败",
                durationMillis: duration,
                zone: writerTimeZone
            )
            currentWriter.close()
        }
        writer = nil
        recording = false
        currentFileName = nil
        configureBackgroundTracking(false)
        refreshRecordings()
        errorMessage = "写入记录文件失败，已停止记录：\(error.localizedDescription)"
        updateDerived(nowUptime: systemUptime())
    }

    private func updateDerived(nowUptime: Double) {
        let gAge = latestFix.map { ageMillis(now: nowUptime, then: $0.elapsedUptimeSeconds) }
        if gnssAgeMillis != gAge { gnssAgeMillis = gAge }
        let newGnssValid = gAge != nil && gAge! <= gnssValidWindowMillis
        if gnssValid != newGnssValid { gnssValid = newGnssValid }

        var newImu: ImuDisplay?
        if let attitude = latestAttitude {
            let age = ageMillis(now: nowUptime, then: attitude.elapsedUptimeSeconds)
            let yawTrue: Double? = declinationDegrees.map {
                AttitudeCalculator.normalizeHeading(attitude.yawMagneticDegrees + $0)
            }
            newImu = ImuDisplay(
                pitchDegrees: attitude.pitchDegrees,
                rollDegrees: attitude.rollDegrees,
                yawMagneticDegrees: attitude.yawMagneticDegrees,
                yawTrueDegrees: yawTrue,
                declinationDegrees: declinationDegrees,
                source: attitude.source,
                accuracy: attitude.sensorAccuracy,
                ageMillis: age
            )
        }
        if imu != newImu { imu = newImu }
        let newImuValid = newImu.map { $0.ageMillis <= imuValidWindowMillis } ?? false
        if imuValid != newImuValid { imuValid = newImuValid }
        if recording {
            let elapsed = max(0, ageMillis(now: nowUptime, then: recordStartUptime))
            if durationMillis != elapsed { durationMillis = elapsed }
        }
    }

    // MARK: Historical track

    func loadTrackFromExternalURL(_ url: URL) {
        loadTrack(url: url, displayName: url.lastPathComponent, securityScoped: true)
    }

    func loadTrack(from file: RecordedFile) {
        loadTrack(url: file.fileURL, displayName: file.name, securityScoped: false)
    }

    private func loadTrack(url: URL, displayName: String, securityScoped: Bool) {
        trackLoadGeneration += 1
        let generation = trackLoadGeneration
        isLoadingTrack = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let didAccess = securityScoped ? url.startAccessingSecurityScopedResource() : false
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }
            let result = TrajectoryFileParser.parse(url: url)
            DispatchQueue.main.async {
                guard let self, generation == self.trackLoadGeneration else { return }
                self.finishLoadingTrack(result, fileName: displayName)
            }
        }
    }

    private func cancelPendingTrackLoad() {
        trackLoadGeneration += 1
        isLoadingTrack = false
    }

    private func finishLoadingTrack(_ result: TrackParseResult, fileName: String) {
        isLoadingTrack = false
        switch result {
        case .failure(let message):
            errorMessage = message
        case .success(let parsed):
            let timeline = TrackTimeline(
                points: parsed.points,
                timestampsUtcMillis: parsed.timesUtcMillis,
                distancesFromStartMeters: parsed.distancesFromStartMeters
            )
            loadedTrack = LoadedTrack(
                fileName: fileName,
                points: parsed.points,
                timeline: timeline,
                totalValidPoints: parsed.totalValidPoints
            )
            loadedProgress = 1.0
            lastLoadedSentIndex = -1
            resendLoadedTrackToMap()
        }
    }

    func discardLoadedTrack() {
        loadedTrack = nil
        loadedProgress = 1.0
        lastLoadedSentIndex = -1
    }

    func exitLoadedTrack() {
        cancelPendingTrackLoad()
        discardLoadedTrack()
        mapBridge?.exitLoadedTrack()
    }

    func setLoadedProgress(_ progress: Double) {
        guard let track = loadedTrack else { return }
        let clamped = min(1.0, max(0.0, progress))
        loadedProgress = clamped
        let pointIndex = track.timeline.pointIndexAt(progress: clamped)
        if pointIndex != lastLoadedSentIndex {
            lastLoadedSentIndex = pointIndex
            mapBridge?.setLoadedTrackProgress(index: pointIndex)
        }
    }

    /// Re-sends the full historical track and current prefix to the map (used after page (re)load).
    func resendLoadedTrackToMap() {
        guard let track = loadedTrack else { return }
        mapBridge?.showLoadedTrack(track.points)
        let index = track.timeline.pointIndexAt(progress: loadedProgress)
        lastLoadedSentIndex = index
        mapBridge?.setLoadedTrackProgress(index: index)
    }

    // MARK: Helpers

    private func makeLogMetadata(startedUtcMillis: Int64, intervalMillis: Int64) -> LogMetadata {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let device = "\(UIDevice.current.model) (\(hardwareIdentifier()))"
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        return LogMetadata(
            appVersion: version,
            device: device,
            systemVersion: system,
            startedUtcMillis: startedUtcMillis,
            logIntervalMillis: intervalMillis
        )
    }

    private func hardwareIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            identifier.append(String(UnicodeScalar(UInt8(value))))
        }
    }

    private func systemUptime() -> Double {
        ProcessInfo.processInfo.systemUptime
    }

    private func nowEpochMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1_000.0).rounded())
    }

    private func ageMillis(now: Double, then: Double) -> Int64 {
        max(0, Int64((now - then) * 1_000.0))
    }

    private func isFresh(nowUptime: Double, thenUptime: Double) -> Bool {
        guard thenUptime > 0.0 else { return false }
        let age = nowUptime - thenUptime
        return age >= 0.0 && age <= Double(imuValidWindowMillis) / 1_000.0
    }
}

// MARK: - CLLocationManagerDelegate

extension TrackingEngine: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        locationAuthorizationDidChange()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard monitoring else { return }
        let now = Date()
        // CoreLocation may deliver a cached/batched/out-of-order list. Select the newest candidate
        // that is actually fresh; accepting a cached fix as "received now" moved the map and trail
        // backwards and made the validity window start at receipt instead of at the actual fix.
        let candidates = locations.filter { candidate in
            let wallAge = now.timeIntervalSince(candidate.timestamp)
            let point = GeoPoint(latitude: candidate.coordinate.latitude, longitude: candidate.coordinate.longitude)
            return candidate.horizontalAccuracy >= 0 && point.isPlottable &&
                wallAge >= -1.0 && wallAge <= Double(gnssValidWindowMillis) / 1_000.0
        }
        guard let location = candidates.max(by: { $0.timestamp < $1.timestamp }) else { return }
        let fixTimeMillis = Int64((location.timestamp.timeIntervalSince1970 * 1_000.0).rounded())
        if let previous = latestFix, fixTimeMillis <= previous.timeUtcMillis { return }
        accept(location)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard monitoring, locationPermission, locationServicesEnabled else { return }
        guard newHeading.headingAccuracy >= 0,
              newHeading.trueHeading >= 0,
              newHeading.magneticHeading >= 0 else { return }
        let trueHeading = newHeading.trueHeading
        let magneticHeading = newHeading.magneticHeading
        declinationDegrees = AttitudeCalculator.normalizeSignedDegrees(trueHeading - magneticHeading)
        // Heading callbacks can be frequent while rotating. onTick() publishes declination to the
        // UI at 10 Hz, so there is no need to invalidate SwiftUI from this callback.
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let clError = error as? CLError else { return }
        switch clError.code {
        case .denied:
            refreshLocationState()
        case .locationUnknown, .network:
            // Transient; CoreLocation keeps trying and the UI remains in "searching" state.
            break
        default:
            break
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
