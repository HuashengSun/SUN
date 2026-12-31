import Foundation

/// Fixed-format date helpers. Log timestamps always use `.` for decimals and `en_US_POSIX`.
enum TimeFormat {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let utcIsoFormatter: DateFormatter = makeFormatter("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", timeZone: TimeZone(secondsFromGMT: 0)!)

    private static func makeFormatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = posixLocale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static func date(millis: Int64) -> Date {
        Date(timeIntervalSince1970: Double(millis) / 1_000.0)
    }

    static func utcIso(_ epochMillis: Int64) -> String {
        utcIsoFormatter.string(from: date(millis: epochMillis))
    }

    static func localIso(_ epochMillis: Int64, timeZone: TimeZone = .current) -> String {
        makeFormatter("yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", timeZone: timeZone).string(from: date(millis: epochMillis))
    }

    static func fileStamp(_ epochMillis: Int64, timeZone: TimeZone = .current) -> String {
        makeFormatter("yyyyMMdd_HHmmss", timeZone: timeZone).string(from: date(millis: epochMillis))
    }

    static func listTime(_ epochMillis: Int64, timeZone: TimeZone = .current) -> String {
        makeFormatter("MM-dd HH:mm", timeZone: timeZone).string(from: date(millis: epochMillis))
    }

    static func dateTimeSeconds(_ epochMillis: Int64, timeZone: TimeZone = .current) -> String {
        makeFormatter("MM-dd HH:mm:ss", timeZone: timeZone).string(from: date(millis: epochMillis))
    }

    static func clockTime(_ epochMillis: Int64, timeZone: TimeZone = .current) -> String {
        makeFormatter("HH:mm:ss", timeZone: timeZone).string(from: date(millis: epochMillis))
    }

    static func duration(_ millis: Int64) -> String {
        let totalSeconds = max(0, millis) / 1_000
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Accepts the timestamp forms written by Android/iOS TuJi: ISO 8601 UTC (`Z`) or with an offset.
    static func parseIsoMillis(_ text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = fractionalParser.date(from: trimmed) ?? plainParser.date(from: trimmed) {
            return Int64((date.timeIntervalSince1970 * 1_000.0).rounded())
        }
        return nil
    }

    private static let fractionalParser: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainParser: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
