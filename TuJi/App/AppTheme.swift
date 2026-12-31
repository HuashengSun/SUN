import Foundation
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }

    static let brandDark = Color(hex: 0x0A3A33)
    static let brandTeal = Color(hex: 0x0C7C70)
    static let brandTealSoft = Color(hex: 0xDCEFEA)
    static let brandMint = Color(hex: 0xB5DCD2)
    static let brandLime = Color(hex: 0xDDF56B)
    static let accent = Color(hex: 0xF25C3D)
    static let accentDark = Color(hex: 0xC94328)
    static let surfaceBg = Color(hex: 0xF2F5F1)
    static let surfaceCard = Color.white
    static let surfaceSoft = Color(hex: 0xF7F9F6)
    static let cardStroke = Color(hex: 0xE3EAE3)
    static let mapPlaceholder = Color(hex: 0xE8EFEA)
    static let trackBlue = Color(hex: 0x2563EB)
    static let textPrimary = Color(hex: 0x152A24)
    static let textSecondary = Color(hex: 0x60736C)
    static let textTertiary = Color(hex: 0x8D9B95)
    static let warningDot = Color(hex: 0xE59A3A)
    static let headerWarning = Color(hex: 0xFFD08A)
    static let dialSky = Color(hex: 0x3C9C8E)
    static let dialGround = Color(hex: 0x123E36)
}

enum DisplayFormat {
    private static let posix = Locale(identifier: "en_US_POSIX")

    private static let groupingFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = posix
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    static func grouped(_ value: Int64) -> String {
        groupingFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func groupedDistance(_ meters: Double) -> String {
        grouped(Int64(max(0.0, meters).rounded()))
    }

    /// Fixed-decimal display. Invalid/missing values become the em dash used throughout the UI.
    static func value(_ value: Double?, decimals: Int) -> String {
        let text = LogFormatter.number(value, decimals: decimals)
        return text.isEmpty ? "—" : text
    }

    static func fixed(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: posix, value)
    }

    static func fileSize(_ bytes: Int64) -> String {
        if bytes < 1_024 { return "\(bytes) B" }
        let kilobytes = Double(bytes) / 1_024.0
        if kilobytes < 1_024.0 {
            return String(format: "%.1f kB", locale: posix, kilobytes)
        }
        return String(format: "%.1f MB", locale: posix, kilobytes / 1_024.0)
    }
}
