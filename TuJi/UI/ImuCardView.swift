import Foundation
import SwiftUI

struct ImuCardView: View {
    @EnvironmentObject private var engine: TrackingEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "gyroscope")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.brandTeal)
                Text("手机姿态")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.textPrimary)
                Spacer(minLength: 8)
                TagView(text: sourceLabel)
            }

            HStack(alignment: .center, spacing: 15) {
                AttitudeDialView(pitch: validImu?.pitchDegrees, roll: validImu?.rollDegrees)
                VStack(alignment: .leading, spacing: 0) {
                    ImuAxisRow(
                        label: "俯仰 PITCH",
                        value: DisplayFormat.value(validImu?.pitchDegrees, decimals: 1),
                        unit: "°",
                        unitFontSize: 12
                    )
                    Rectangle().fill(Color.cardStroke).frame(height: 1)
                    ImuAxisRow(
                        label: "横滚 ROLL",
                        value: DisplayFormat.value(validImu?.rollDegrees, decimals: 1),
                        unit: "°",
                        unitFontSize: 12
                    )
                    Rectangle().fill(Color.cardStroke).frame(height: 1)
                    ImuAxisRow(
                        label: "航向 YAW",
                        value: DisplayFormat.value(yawValue, decimals: 1),
                        unit: yawReference,
                        unitFontSize: yawReference.count > 1 ? 10 : 12
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.top, 12)

            HStack(alignment: .center, spacing: 8) {
                Text(infoText)
                    .font(.system(size: 10))
                    .foregroundColor(.textSecondary)
                    .lineSpacing(1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(ageText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 104, alignment: .trailing)
            }
            .padding(.top, 11)
        }
        .tujiCard()
    }

    private var validImu: ImuDisplay? {
        engine.imuValid ? engine.imu : nil
    }

    private var sourceLabel: String {
        if let imu = engine.imu { return imu.source.shortLabel }
        if let source = engine.sensorSource { return source.shortLabel }
        return "无姿态传感器"
    }

    private var yawValue: Double? {
        guard let imu = validImu else { return nil }
        return imu.yawTrueDegrees ?? imu.yawMagneticDegrees
    }

    private var yawReference: String {
        guard let imu = validImu else { return "°" }
        return imu.yawTrueDegrees != nil ? "° 真北" : "° 磁北"
    }

    private var infoText: String {
        if validImu != nil {
            return "PITCH 顶部抬起为正；\nROLL 左侧抬起为正；\nYAW 顺时针为正"
        }
        if engine.imu != nil { return "姿态数据已过期，等待传感器恢复…" }
        return "等待姿态传感器…"
    }

    private var ageText: String {
        guard let imu = validImu else { return "" }
        return String(
            format: "%.2f s 前更新",
            locale: Locale(identifier: "en_US_POSIX"),
            Double(imu.ageMillis) / 1_000.0
        )
    }
}

private struct ImuAxisRow: View {
    let label: String
    let value: String
    let unit: String
    let unitFontSize: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundColor(.textPrimary)
                .lineLimit(1)
                .frame(width: 76, alignment: .trailing)
            Text(unit)
                .font(.system(size: unitFontSize))
                .foregroundColor(.textSecondary)
                .lineLimit(1)
                .padding(.leading, 3)
                .frame(minWidth: 20, alignment: .leading)
        }
        .frame(height: 32)
    }
}
