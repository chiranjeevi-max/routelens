import Foundation

/// Presentation formatting shared by the app and its tests.
public enum Format {
    private static let byteUnits = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]
    private static let rateUnits = ["B/s", "kB/s", "MB/s", "GB/s", "TB/s", "PB/s"]
    private static let compactUnits = ["K", "M", "G", "T"]

    public static func bytes(_ value: UInt64) -> String {
        scaled(value, base: 1024, units: byteUnits, decimals: 1)
    }

    public static func rate(_ value: UInt64) -> String {
        scaled(value, base: 1_000, units: rateUnits, decimals: 1)
    }

    public static func compactRate(_ value: UInt64) -> String {
        guard value >= 1_000 else { return "\(value)" }
        var amount = Double(value)
        var index = -1
        while amount >= 1_000, index < compactUnits.count - 1 {
            amount /= 1_000
            index += 1
        }

        let step = 0.05
        if index < compactUnits.count - 1, amount >= 1_000 - step / 2 {
            amount /= 1_000
            index += 1
        }
        return String(format: "%.1f%@", amount, compactUnits[index])
    }

    public static func count(_ value: Int, locale: Locale = .current) -> String {
        value.formatted(.number.locale(locale))
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "—" }
        if seconds <= 0 { return "0 ms" }
        if seconds < 1 {
            let milliseconds = seconds * 1_000
            if milliseconds >= 999.5 { return String(format: "%.2f s", seconds) }
            return String(format: "%.0f ms", milliseconds)
        }
        return String(format: "%.2f s", seconds)
    }

    public static func expiry(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "—" }
        let delta = date.timeIntervalSince(now)
        if delta <= 0 { return "Expired" }
        if delta < 59.5 { return String(format: "%.0fs", delta) }
        if delta < 3_570 { return String(format: "%.0fm", delta / 60) }
        if delta < 86_220 { return String(format: "%.1fh", delta / 3_600) }
        return String(format: "%.1fd", delta / 86_400)
    }

    public static func timestamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        date.formatted(eventTimeStyle(timeZone: timeZone))
    }

    public static func iso8601(_ date: Date) -> String {
        date.formatted(iso8601Style)
    }

    private static func scaled(
        _ value: UInt64,
        base: Double,
        units: [String],
        decimals: Int
    ) -> String {
        var amount = Double(value)
        var index = 0
        while amount >= base, index < units.count - 1 {
            amount /= base
            index += 1
        }

        // Promote after rounding so a value never displays as "1024.0 KiB".
        let step = 1 / pow(10, Double(decimals))
        if index < units.count - 1, amount >= base - step / 2 {
            amount /= base
            index += 1
        }

        if index == 0 {
            return "\(value) \(units[0])"
        }
        return String(format: "%.\(decimals)f %@", amount, units[index])
    }

    // Date.FormatStyle is a Sendable value; an explicit time zone keeps table
    // cells and the inspector deterministic without a shared formatter lock.
    private static func eventTimeStyle(timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(
            date: .omitted,
            time: .omitted,
            locale: Locale(identifier: "en_US_POSIX"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
        .second(.twoDigits)
        .secondFraction(.fractional(3))
    }

    private static let iso8601Style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
