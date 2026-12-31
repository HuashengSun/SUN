import Combine
import Foundation
import WebKit

/// Owns the native side of the WKWebView <-> AMap JS bridge.
///
/// Commands issued before the page reports ready are queued and replayed. A `loadedTrackEnded`
/// event is emitted only when the JS page itself ends historical playback (for example when the
/// user taps "回到位置"), so recreating the web view can never look like a user action.
final class MapBridge: NSObject, ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isFollowing = true
    @Published private(set) var isSatellite = false
    @Published private(set) var isLoadedTrack = false
    @Published private(set) var mapError: String?

    let loadedTrackEnded = PassthroughSubject<Void, Never>()

    private struct PendingCommand {
        let key: String?
        let javascript: String
    }

    private weak var webView: WKWebView?
    private var pendingCommands: [PendingCommand] = []
    private var pendingLiveFix: GnssFix?
    private var pendingTrackPoints: [GeoPoint]?
    private var liveFlushWorkItem: DispatchWorkItem?
    private var trackFlushWorkItem: DispatchWorkItem?
    private var lastLiveDispatchUptime = 0.0
    private var lastTrackDispatchUptime = 0.0
    private let minimumLiveInterval = 0.1
    private let minimumTrackInterval = 0.25

    func attach(_ webView: WKWebView) {
        self.webView = webView
        pendingCommands.removeAll()
        cancelPendingVisualFlushes()
        // makeUIView runs inside a SwiftUI view update. Defer @Published resets to the next main
        // run-loop turn so publishing never happens during that update.
        DispatchQueue.main.async { [weak self, weak webView] in
            guard let self, let webView, self.webView === webView else { return }
            self.isReady = false
            self.isFollowing = true
            self.isSatellite = false
            self.isLoadedTrack = false
            self.mapError = nil
        }
    }

    /// Only the web view that is currently attached may detach the bridge. A late dismantle
    /// callback from a replaced view must never clear the reference to its successor.
    func detach(_ webView: WKWebView) {
        guard self.webView === webView else { return }
        self.webView = nil
        pendingCommands.removeAll()
        cancelPendingVisualFlushes()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.webView == nil else { return }
            self.isReady = false
            self.isLoadedTrack = false
            self.isFollowing = true
            self.isSatellite = false
        }
    }

    func reportMapError(_ message: String) {
        mapError = message
        isReady = false
    }

    /// The WKWebView content process died or the page must be recreated. Drop stale JS commands;
    /// ContentView will replay the newest live/history state when the fresh page reports ready.
    func prepareForReload() {
        isReady = false
        isFollowing = true
        isSatellite = false
        isLoadedTrack = false
        mapError = nil
        pendingCommands.removeAll()
        cancelPendingVisualFlushes()
    }

    /// Drops throttled live/track snapshots that belong to a page that is going away. The new page
    /// receives the complete current state from ContentView.resyncMap() once it reports ready.
    private func cancelPendingVisualFlushes() {
        liveFlushWorkItem?.cancel()
        liveFlushWorkItem = nil
        trackFlushWorkItem?.cancel()
        trackFlushWorkItem = nil
        pendingLiveFix = nil
        pendingTrackPoints = nil
    }

    // MARK: Native -> JS

    func updateLive(_ fix: GnssFix) {
        pendingLiveFix = fix
        scheduleLiveFlush()
    }

    private func scheduleLiveFlush() {
        guard liveFlushWorkItem == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let delay = max(0.0, minimumLiveInterval - (now - lastLiveDispatchUptime))
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.liveFlushWorkItem = nil
            guard let fix = self.pendingLiveFix else { return }
            self.pendingLiveFix = nil
            self.lastLiveDispatchUptime = ProcessInfo.processInfo.systemUptime
            self.dispatchLive(fix)
        }
        liveFlushWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func dispatchLive(_ fix: GnssFix) {
        let gcj = CoordinateConverter.wgs84ToGcj02(latitude: fix.latitude, longitude: fix.longitude)
        let heading: Any = fix.bearingDegrees ?? NSNull()
        let accuracy: Any = fix.accuracyMeters ?? NSNull()
        send(
            invoke("updateLive", [gcj.longitude, gcj.latitude, heading, accuracy, fix.bearingDegrees != nil]),
            coalesceKey: "live"
        )
    }

    func clearMarker() {
        send(invoke("clearMarker", []))
    }

    func setTrack(_ points: [GeoPoint]) {
        pendingTrackPoints = points
        scheduleTrackFlush()
    }

    private func scheduleTrackFlush() {
        guard trackFlushWorkItem == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let delay = max(0.0, minimumTrackInterval - (now - lastTrackDispatchUptime))
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.trackFlushWorkItem = nil
            guard let points = self.pendingTrackPoints else { return }
            self.pendingTrackPoints = nil
            self.lastTrackDispatchUptime = ProcessInfo.processInfo.systemUptime
            self.send(self.invoke("setTrack", [self.pathArgument(points)]), coalesceKey: "track")
        }
        trackFlushWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func showLoadedTrack(_ points: [GeoPoint]) {
        send(invoke("showLoadedTrack", [pathArgument(points)]))
    }

    func setLoadedTrackProgress(index: Int) {
        send(invoke("setLoadedTrackProgress", [index]))
    }

    func exitLoadedTrack() {
        send(invoke("exitLoadedTrack", []))
    }

    func recenter() {
        send(invoke("recenter", []))
    }

    func zoomIn() {
        send(invoke("zoomIn", []))
    }

    func zoomOut() {
        send(invoke("zoomOut", []))
    }

    func toggleMapType() {
        send(invoke("toggleMapType", []))
    }

    /// Converts raw WGS84 points to GCJ-02 pairs `[longitude, latitude]` for AMap.
    private func pathArgument(_ points: [GeoPoint]) -> [[Double]] {
        points.compactMap { point in
            guard point.isPlottable else { return nil }
            let gcj = CoordinateConverter.wgs84ToGcj02(latitude: point.latitude, longitude: point.longitude)
            guard gcj.longitude.isFinite, gcj.latitude.isFinite else { return nil }
            return [gcj.longitude, gcj.latitude]
        }
    }

    private func invoke(_ method: String, _ arguments: [Any]) -> String {
        let encoded = arguments.map(encodeJSONValue).joined(separator: ",")
        return "window.TujiMap&&window.TujiMap.\(method)(\(encoded))"
    }

    private func encodeJSONValue(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
              let text = String(data: data, encoding: .utf8) else {
            return "null"
        }
        // JSONSerialization produced a one-element array; strip its outer brackets.
        return String(text.dropFirst().dropLast())
    }

    private func send(_ javascript: String, coalesceKey: String? = nil) {
        guard let webView else { return }
        guard isReady else {
            // While the page is loading/reloading, keep only the newest live position and track.
            // Replaying every intermediate update as a burst made the map freeze exactly when the
            // page became ready. Other commands keep their order, with a hard bound on the queue.
            if let coalesceKey {
                pendingCommands.removeAll { $0.key == coalesceKey }
            }
            pendingCommands.append(PendingCommand(key: coalesceKey, javascript: javascript))
            // Keep a bounded queue if the map is offline for a long time; the newest live/track
            // state matters most. Loading UI normally replays state when the page becomes ready.
            if pendingCommands.count > 60 {
                pendingCommands.removeFirst(pendingCommands.count - 60)
            }
            return
        }
        webView.evaluateJavaScript(javascript, completionHandler: nil)
    }

    private func flushPendingCommands() {
        guard isReady, let webView else { return }
        let commands = pendingCommands
        pendingCommands.removeAll()
        for command in commands {
            webView.evaluateJavaScript(command.javascript, completionHandler: nil)
        }
    }

    private func boolPayload(_ payload: Any?) -> Bool {
        if let value = payload as? Bool { return value }
        if let number = payload as? NSNumber { return number.boolValue }
        return false
    }
}

extension MapBridge: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "tuji",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        let payload = body["payload"]

        switch type {
        case "ready":
            isReady = true
            mapError = nil
            isFollowing = true
            isSatellite = false
            isLoadedTrack = false
            flushPendingCommands()
        case "follow":
            isFollowing = boolPayload(payload)
        case "mapType":
            isSatellite = boolPayload(payload)
        case "loadedTrack":
            let active = boolPayload(payload)
            isLoadedTrack = active
            if !active { loadedTrackEnded.send() }
        case "error":
            mapError = (payload as? String) ?? "地图加载失败"
            isReady = false
        default:
            break
        }
    }
}
