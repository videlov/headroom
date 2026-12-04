import Foundation

/// Date, time and money text for the popup and the menu bar. The date formatters are
/// created once.
enum Format {
    /// "18:03", in the system's time style.
    static func time(_ date: Date) -> String {
        shortTime.string(from: date)
    }

    /// "at 21:09" for the session; "on 15 Oct 2026 at 03:59" for weekly limits.
    static func reset(_ date: Date, includeDate: Bool = false) -> String {
        includeDate ? "on \(dateAndTime.string(from: date))" : "at \(shortTime.string(from: date))"
    }

    /// When a limit resets, short, for the popup: "16:40" today, "Fri 08:00" within the next
    /// six days, "29. Oct at 08:00" after that (en_DE), so a weekday never stands for two dates.
    static func resetShort(_ date: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return shortTime.string(from: date) }
        if date.timeIntervalSince(now) < 6 * 86_400 { return weekdayTime.string(from: date) }
        return dayMonthTime.string(from: date)
    }

    /// The line under a limit's name: the time left, "Resets in 2h 38m". Past the reset, with
    /// numbers that aren't current, the time: a countdown would stay at "1m".
    static func resetLine(_ date: Date, now: Date = Date()) -> String {
        date > now ? "Resets in \(countdown(to: date, now: now))" : "Resets \(resetShort(date, now: now))"
    }

    /// "Oct 15".
    static func monthDay(_ date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    /// A day in the locale's order, for the week chart: "27. Nov" (en_DE), "Nov 27" (en_US).
    static func shortDate(_ date: Date) -> String {
        dayMonth.string(from: date)
    }

    /// How long a session has been in its state: "8m", "1h 25m", "1d 15h", "<1m".
    static func elapsed(since date: Date, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "<1m" : duration(minutes: minutes)
    }

    /// A pace in percent: "6.1%" below 10, "14%" from there.
    static func percent(_ value: Double) -> String {
        value < 9.95 ? String(format: "%.1f%%", value) : "\(Int(value.rounded()))%"
    }

    /// How long until a limit runs out at the current pace, for the popup: "~1h 50m" on a
    /// 5-minute grid, from 12 hours on the hour ("~14h", "~2d 5h"). The forecast isn't more
    /// precise than that, and a far one shifts with every hour of use or rest.
    static func runOutIn(_ date: Date, now: Date = Date()) -> String {
        let minutes = date.timeIntervalSince(now) / 60
        let grid = minutes < 12 * 60 ? 5.0 : 60.0
        return "~" + duration(minutes: Int(max(1, (minutes / grid).rounded()) * grid))
    }

    /// When a limit runs out at the current pace, in a sentence: "around 16:05" within 12
    /// hours, "on Thursday" within six days, "on 21. Oct" after that.
    static func runOutLong(_ date: Date, now: Date = Date()) -> String {
        let ahead = date.timeIntervalSince(now)
        if ahead < 12 * 3600 { return "around " + shortTime.string(from: date) }
        return "on " + (ahead < 6 * 86_400 ? weekdayLong : dayMonth).string(from: date)
    }

    /// "2d 5h", "11h 20m" or "45m" until `date`, rounded up to the minute; at least "1m".
    static func countdown(to date: Date, now: Date = Date()) -> String {
        duration(minutes: max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up))))
    }

    private static func duration(minutes: Int) -> String {
        let (d, h, m) = (minutes / 1440, minutes % 1440 / 60, minutes % 60)
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return "\(m)m"
    }

    /// "$4.64", or "EUR 4.64" for other currencies.
    static func money(_ minor: Int, currency: String) -> String {
        let value = Double(minor) / 100
        return currency == "USD"
            ? String(format: "$%.2f", value)
            : String(format: "%@ %.2f", currency, value)
    }

    /// "€4.64": the currency's symbol where it has one, for the menu bar.
    static func shortMoney(_ minor: Int, currency: String) -> String {
        let amount = String(format: "%.2f", Double(minor) / 100)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        let symbol = formatter.currencySymbol ?? currency
        return symbol == currency ? "\(currency) \(amount)" : symbol + amount
    }

    /// "just now", "5 mins ago", "2 hours ago", "1 day ago".
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let elapsed = Int(now.timeIntervalSince(date))
        if elapsed < 60 { return "just now" }
        if elapsed < 3600 {
            let m = elapsed / 60
            return "\(m) min\(m == 1 ? "" : "s") ago"
        }
        if elapsed < 86_400 {
            let h = elapsed / 3600
            return "\(h) hour\(h == 1 ? "" : "s") ago"
        }
        let d = elapsed / 86_400
        return "\(d) day\(d == 1 ? "" : "s") ago"
    }

    private static let shortTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    /// The time follows the system's 12- or 24-hour setting, as in the session line.
    private static let dateAndTime: DateFormatter = {
        let formatter = DateFormatter()
        let time = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current) ?? "HH:mm"
        formatter.dateFormat = "d MMM yyyy 'at' \(time)"
        return formatter
    }()

    private static let weekdayTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEjmm")
        return formatter
    }()

    private static let dayMonthTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMMjmm")
        return formatter
    }()

    private static let weekdayLong: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        return formatter
    }()

    private static let dayMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter
    }()

    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()
}
