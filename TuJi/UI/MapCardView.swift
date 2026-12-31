import SwiftUI

struct MapCardView: View {
    @EnvironmentObject private var engine: TrackingEngine
    @EnvironmentObject private var mapBridge: MapBridge
    let mapHeight: CGFloat

    var body: some View {
        ZStack {
            MapWebView(bridge: mapBridge)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(height: mapHeight)
        .background(Color.mapPlaceholder)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
        .overlay(alignment: .topLeading) {
            if mapBridge.isReady {
                topLeftControls.padding(12)
            }
        }
        .overlay(alignment: .topTrailing) {
            if mapBridge.isReady {
                mapTypeButton.padding(12)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if mapBridge.isReady, engine.latestFix != nil {
                recenterButton.padding(12)
            }
        }
        .overlay {
            if mapBridge.isReady, mapBridge.mapError == nil, showCallToAction {
                callToAction
            }
        }
    }

    private var showStatusPill: Bool {
        !engine.locationPermission || !engine.locationServicesEnabled || !engine.gnssValid
    }

    private var topLeftControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showStatusPill {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.warningDot)
                        .frame(width: 8, height: 8)
                    Text(engine.mapStatusText)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.96))
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
            }

            VStack(spacing: 6) {
                MapRoundButton(systemName: "plus", accessibilityLabel: "放大地图") {
                    mapBridge.zoomIn()
                }
                MapRoundButton(systemName: "minus", accessibilityLabel: "缩小地图") {
                    mapBridge.zoomOut()
                }
            }
        }
    }

    private var mapTypeButton: some View {
        Button {
            mapBridge.toggleMapType()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.brandTeal)
                Text(mapBridge.isSatellite ? "标准地图" : "卫星影像")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.brandDark)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Color.white)
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mapBridge.isSatellite ? "切换到标准地图" : "切换到卫星影像")
    }

    private var recenterButton: some View {
        Button {
            mapBridge.recenter()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "location.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.brandTeal)
                Text(mapBridge.isFollowing ? "跟随中" : "回到位置")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.brandDark)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Color.white)
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("回到当前位置")
    }

    private var showCallToAction: Bool {
        !engine.locationPermission || !engine.locationServicesEnabled
    }

    private var callToActionTitle: String {
        if !engine.locationPermission {
            return engine.precisionReduced
                ? "需要精确位置，开启“精确位置”后继续"
                : "允许定位，在地图上查看实时位置"
        }
        return "系统定位已关闭，开启后即可继续"
    }

    private var callToActionButtonTitle: String {
        if !engine.locationPermission {
            return engine.precisionReduced ? "重新授权" : "授权定位"
        }
        return "去开启"
    }

    private var callToAction: some View {
        VStack(spacing: 11) {
            Text(callToActionTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            TujiButton(
                title: callToActionButtonTitle,
                systemImage: "location.fill",
                kind: .primary,
                fullWidth: true,
                height: 44,
                fontSize: 13
            ) {
                engine.beginLocationAccess(.monitor)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 15)
        .padding(.bottom, 12)
        .frame(maxWidth: 260)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
        .padding(.horizontal, 22)
    }
}

private struct MapRoundButton: View {
    let systemName: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(.brandDark)
                .frame(width: 42, height: 42)
                .background(Color.white)
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
