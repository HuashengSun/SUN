import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum ActiveSheet: Identifiable {
    case interval
    case files
    case saved(RecordingSummary)

    var id: String {
        switch self {
        case .interval: return "interval"
        case .files: return "files"
        case .saved(let summary): return "saved-\(summary.id.uuidString)"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var engine: TrackingEngine
    @EnvironmentObject private var mapBridge: MapBridge
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeSheet: ActiveSheet?
    @State private var showRootImporter = false

    private let footerNote = "TXT · UTF-8 · 记录原始 WGS84 · 空字段表示暂无有效数据"

    var body: some View {
        ZStack {
            Color.surfaceBg.ignoresSafeArea()
            VStack(spacing: 0) {
                HeaderView(onFiles: { activeSheet = .files })
                    .alert(permissionAlertTitle, isPresented: permissionAlertPresented) {
                        permissionAlertButtons
                    } message: {
                        Text(permissionAlertMessage)
                    }

                adaptiveLayout
            }
        }
        .onAppear { engine.startMonitoring() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                engine.refreshLocationState()
                engine.requestFreshLocation()
                resyncMap()
            }
        }
        .onChange(of: engine.savedSummary?.id) { newID in
            guard newID != nil, let summary = engine.savedSummary else { return }
            activeSheet = .saved(summary)
        }
        .onReceive(engine.$latestFix) { fix in
            if let fix { mapBridge.updateLive(fix) }
        }
        .onReceive(engine.$liveTrack) { points in
            mapBridge.setTrack(points)
        }
        .onReceive(mapBridge.loadedTrackEnded) { _ in
            engine.discardLoadedTrack()
        }
        .onReceive(mapBridge.$isReady.removeDuplicates()) { ready in
            if ready { resyncMap() }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .interval:
                IntervalPickerSheet(initialMillis: engine.activeIntervalMillis) { millis in
                    engine.updateSaveInterval(millis)
                }
            case .files:
                RecordingsSheetView()
            case .saved(let summary):
                SavedSheetView(summary: summary)
            }
        }
        .fileImporter(
            isPresented: $showRootImporter,
            allowedContentTypes: [.plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { engine.loadTrackFromExternalURL(url) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    engine.errorMessage = "选择文件失败：\(error.localizedDescription)"
                }
            }
        }
        .alert("提示", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(engine.errorMessage ?? "")
        }
    }

    // MARK: Layouts

    /// One stable view tree for every device orientation and size class. Switching to a different
    /// portrait/landscape branch made SwiftUI dismantle the WKWebView and create a new one while the
    /// old coordinator's detach callback could clear the new bridge, losing the marker and freezing
    /// the map. `AnyLayout` changes only the layout container, so the same web view instance (and
    /// its DOM/SDK state) survives every rotation.
    private var adaptiveLayout: some View {
        GeometryReader { proxy in
            let isRegular = horizontalSizeClass == .regular
            let isLandscape = isRegular && proxy.size.width > proxy.size.height
            let layout: AnyLayout = isLandscape
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                : AnyLayout(VStackLayout(spacing: isRegular ? 12 : 0))

            layout {
                mapColumn(isRegular: isRegular, isLandscape: isLandscape, size: proxy.size)
                cardsColumn(isRegular: isRegular, isLandscape: isLandscape)
            }
            .padding(.horizontal, isRegular ? 18 : 0)
            .padding(.top, isRegular ? 12 : 0)
            .frame(maxWidth: isRegular ? 1_180 : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// The map is always the first child of the first layout column, keeping its structural
    /// identity regardless of orientation, history mode, or compact/regular size class.
    private func mapColumn(isRegular: Bool, isLandscape: Bool, size: CGSize) -> some View {
        let mapHeight: CGFloat
        if !isRegular {
            mapHeight = 300
        } else if isLandscape {
            let timelineReserve: CGFloat = engine.loadedTrack != nil ? 214 : 0
            mapHeight = max(280, size.height - 36 - timelineReserve)
        } else {
            // Record card plus the side-by-side GNSS/IMU row need about 450pt; a timeline adds ~210pt.
            let cardsReserve: CGFloat = 450 + (engine.loadedTrack != nil ? 210 : 0)
            mapHeight = max(260, min(680, size.height - cardsReserve - 36))
        }

        return VStack(spacing: 12) {
            MapCardView(mapHeight: mapHeight)
                .padding(.horizontal, isRegular ? 0 : 14)
                .padding(.top, isRegular ? 0 : 12)
            if isLandscape, engine.loadedTrack != nil {
                TimelineCardView()
            }
            if isLandscape {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isLandscape ? .infinity : nil, alignment: .top)
    }

    private func cardsColumn(isRegular: Bool, isLandscape: Bool) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                if !isLandscape, engine.loadedTrack != nil {
                    TimelineCardView()
                }
                recordCard
                if isRegular, !isLandscape {
                    HStack(alignment: .top, spacing: 12) {
                        GnssCardView()
                            .frame(maxWidth: .infinity, alignment: .top)
                        ImuCardView()
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                } else {
                    GnssCardView()
                    ImuCardView()
                }
                footer
            }
            .padding(.horizontal, isRegular ? 0 : 14)
            .padding(.top, isRegular ? 0 : 12)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var recordCard: some View {
        RecordCardView(
            onRecord: {
                if engine.isRecording {
                    engine.stopRecording(reason: "用户停止")
                } else {
                    engine.beginLocationAccess(.record)
                }
            },
            onInterval: { activeSheet = .interval },
            onTrack: {
                if engine.loadedTrack != nil {
                    engine.exitLoadedTrack()
                } else {
                    showRootImporter = true
                }
            }
        )
    }

    private var footer: some View {
        Text(footerNote)
            .font(.system(size: 10))
            .foregroundColor(.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
    }

    // MARK: Map synchronization

    private func resyncMap() {
        if let fix = engine.latestFix { mapBridge.updateLive(fix) }
        mapBridge.setTrack(engine.liveTrack)
        engine.resendLoadedTrackToMap()
    }

    // MARK: Alerts and bindings

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { engine.errorMessage != nil },
            set: { presented in
                if !presented { engine.errorMessage = nil }
            }
        )
    }

    private var permissionAlertPresented: Binding<Bool> {
        Binding(
            get: { engine.permissionAlert != nil },
            set: { presented in
                if !presented { engine.permissionAlert = nil }
            }
        )
    }

    private var permissionAlertTitle: String {
        switch engine.permissionAlert {
        case .preciseRequired: return "请重新选择“精确位置”"
        case .permissionDenied: return "需要精确位置权限"
        case .locationServicesOff: return "开启系统定位"
        case .none: return ""
        }
    }

    private var permissionAlertMessage: String {
        switch engine.permissionAlert {
        case .preciseRequired:
            return "您选择了“大致位置”。途迹需要读取精确坐标，使用“大致位置”无法继续定位和记录。\n\n请重新选择“精确位置”；如果系统不再弹出选择框，请到系统设置中为本应用开启“精确位置”。\n\n在获得精确位置之前，无法继续。"
        case .permissionDenied:
            return "途迹需要“精确位置”来读取定位的经纬度、高度、速度和方向。请到系统设置中为本应用开启定位权限，并打开“精确位置”。\n\n姿态传感器不需要额外权限。"
        case .locationServicesOff:
            return "请打开手机的系统定位开关，开启后返回途迹即可继续。"
        case .none:
            return ""
        }
    }

    @ViewBuilder
    private var permissionAlertButtons: some View {
        switch engine.permissionAlert {
        case .preciseRequired:
            Button("重新选择精确位置") { engine.retryPreciseLocation() }
            Button("去系统设置") { engine.openSystemSettings() }
            Button("取消", role: .cancel) { engine.cancelPendingAction() }
        case .permissionDenied:
            Button("去系统设置") { engine.openSystemSettings() }
            Button("取消", role: .cancel) { engine.cancelPendingAction() }
        case .locationServicesOff:
            Button("去开启") { engine.openSystemSettings() }
            Button("取消", role: .cancel) { engine.cancelPendingAction() }
        case .none:
            EmptyView()
        }
    }
}

struct HeaderView: View {
    @EnvironmentObject private var engine: TrackingEngine
    let onFiles: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.brandLime)
                    .frame(width: 40, height: 40)
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.brandDark)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text("途迹")
                    .font(.system(size: 19, weight: .bold))
                    .kerning(1.2)
                    .foregroundColor(.white)
                Text("GNSS / IMU 记录仪")
                    .font(.system(size: 10))
                    .kerning(0.5)
                    .foregroundColor(.brandMint)
                    .padding(.top, 1)
            }
            .padding(.leading, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Text(engine.headerStatusText)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                .fixedSize(horizontal: true, vertical: false)

            Button(action: onFiles) {
                Image(systemName: "folder")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 2)
            .accessibilityLabel("记录文件")
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 13)
        .background(Color.brandDark.ignoresSafeArea(edges: .top))
    }

    private var statusColor: Color {
        if engine.recording { return .brandLime }
        if engine.headerStatusIsWarning { return .headerWarning }
        return .brandMint
    }
}
