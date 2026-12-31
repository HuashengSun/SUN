import Foundation

/// Supported TXT snapshot intervals. On-screen values refresh on new data; only TXT writes use this.
enum RecordInterval {
    static let defaultMillis: Int64 = 1_000
    static let options: [Int64] = [200, 500, 1_000, 2_000, 5_000, 10_000]
    static let defaultsKey = "log_interval_ms"

    static func sanitize(_ millis: Int64) -> Int64 {
        options.contains(millis) ? millis : defaultMillis
    }

    static func storedMillis(defaults: UserDefaults = .standard) -> Int64 {
        if defaults.object(forKey: defaultsKey) == nil { return defaultMillis }
        return sanitize(Int64(defaults.double(forKey: defaultsKey)))
    }

    static func persist(_ millis: Int64, defaults: UserDefaults = .standard) {
        defaults.set(Double(sanitize(millis)), forKey: defaultsKey)
    }

    static func secondsLabel(_ millis: Int64) -> String {
        let safe = sanitize(millis)
        return safe % 1_000 == 0 ? String(safe / 1_000) : String(format: "%.1f", locale: posixLocale, Double(safe) / 1_000.0)
    }

    static func frequencyLabel(_ millis: Int64) -> String {
        let safe = sanitize(millis)
        if safe == 1_000 { return "1" }
        var text = String(format: "%.1f", locale: posixLocale, 1_000.0 / Double(safe))
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// Compact label for the record card, e.g. "每 0.2 秒".
    static func label(_ millis: Int64) -> String {
        "每 \(secondsLabel(millis)) 秒"
    }

    /// Label for the wheel picker, e.g. "每 0.2 秒（约 5 Hz）".
    static func dialogLabel(_ millis: Int64) -> String {
        "\(label(millis))（约 \(frequencyLabel(millis)) Hz）"
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")
}
