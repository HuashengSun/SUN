import Foundation
import SwiftUI

struct GnssCardView: View {
    @EnvironmentObject private var engine: TrackingEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "location.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.brandTeal)
                Text("卫星定位")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.textPrimary)
                Spacer(minLength: 8)
                TagView(text: "WGS84")
            }

            HStack(alignment: .center, spacing: 0) {
                coordinateColumn(label: "经度 LON", value: DisplayFormat.value(fix?.longitude, decimals: 7))
                Rectangle()
                    .fill(Color.cardStroke)
                    .frame(width: 1, height: 40)
                    .padding(.horizontal, 10)
                coordinateColumn(label: "纬度 LAT", value: DisplayFormat.value(fix?.latitude, decimals: 7))
            }
            .padding(.top, 12)

            HStack(alignment: .top, spacing: 0) {
                metricColumn(label: "海拔高度", value: DisplayFormat.value(fix?.altitudeMeters, decimals: 1), unit: "m")
                metricColumn(label: "速度", value: DisplayFormat.value(fix?.speedMetersPerSecond, decimals: 2), unit: "m/s")
                metricColumn(label: "方向", value: DisplayFormat.value(fix?.bearingDegrees, decimals: 1), unit: "°")
            }
            .padding(.top, 13)

            Text(infoText)
                .font(.system(size: 11))
                .foregroundColor(.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .padding(.top, 11)
                .frame(maxWidth: .infinity, alignment: .leading)

            // CoreLocation exposes no public satellite-count API. Keep the limitation visible
            // instead of showing a zero that would look like a valid measurement.
            Text("卫星数：iOS 系统不提供（TXT 两列留空）")
                .font(.system(size: 10))
                .foregroundColor(.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .padding(.top, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tujiCard()
    }

    private var fix: GnssFix? {
        engine.gnssValid ? engine.latestFix : nil
    }

    private func coordinateColumn(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .kerning(0.4)
                .foregroundColor(.textSecondary)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metricColumn(label: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundColor(.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var infoText: String {
        if let fix, let age = engine.gnssAgeMillis {
            var parts: [String] = []
            if let accuracy = fix.accuracyMeters {
                parts.append(String(format: "水平精度 ±%.1f m", locale: Self.posix, accuracy))
            } else {
                parts.append("水平精度 — m")
            }
            parts.append(String(format: "%.1f s 前更新", locale: Self.posix, Double(age) / 1_000.0))
            return parts.joined(separator: " · ")
        }
        if engine.latestFix != nil, let age = engine.gnssAgeMillis {
            return String(format: "定位已过期 %.1f s · 等待新的 GNSS 数据", locale: Self.posix, Double(age) / 1_000.0)
        }
        if !engine.locationPermission { return "尚未授权精确位置" }
        if !engine.locationServicesEnabled { return "系统定位已关闭" }
        return "等待 GNSS 定位…"
    }

    private static let posix = Locale(identifier: "en_US_POSIX")
}
