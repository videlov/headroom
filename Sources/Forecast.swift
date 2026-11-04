import Foundation

/// Whether a limit lasts until it resets if usage goes on as it has: one speed, the fading
/// average from UsagePace, carried to the reset.
struct Forecast: Equatable {
    enum Limit: String {
        case session, weekly

        /// From the window's start to its reset.
        var length: TimeInterval { self == .session ? 5 * 3600 : 7 * 86_400 }
        /// No forecast this early in a window, where one burst would decide it.
        var settling: TimeInterval { self == .session ? 20 * 60 : 12 * 3600 }
        /// How long until usage counts half as much in the speed.
        var halfLife: TimeInterval { self == .session ? 90 * 60 : 2 * 86_400 }
        /// The quiet time the speed assumes before the window, so that a burst at a session's
        /// start doesn't count as its pace.
        var quietStart: TimeInterval { self == .session ? 3600 : 0 }
        /// How close a run-out has to be for the alert. Further off, the forecast still changes
        /// too much to interrupt anyone: yellow is the early sign.
        var alertLead: TimeInterval { self == .session ? 90 * 60 : 2 * 86_400 }
    }

    /// Below this a forecast says little.
    static let minimumPercent = 10

    /// Where the limit would stand at the reset, in %.
    var atReset: Double
    /// When the limit reaches 100 %; nil when it lasts until the reset.
    var runsOutAt: Date?
    var resetsAt: Date

    var runsOut: Bool { runsOutAt != nil }
}

extension Forecast {
    /// `speed` in % per hour. Returns nil where a forecast would mean little: no reset time,
    /// used up, below `minimumPercent`, or early in the window.
    init?(_ window: UsageWindow, limit: Limit, speed: Double, now: Date) {
        guard let resetsAt = window.resetsAt, resetsAt > now,
              window.percent >= Self.minimumPercent, window.percent < 100 else { return nil }
        // Compared in seconds, which stay exact; the speed is per hour.
        let left = resetsAt.timeIntervalSince(now)
        guard limit.length - left >= limit.settling else { return nil }
        let used = Double(window.percent)
        atReset = used + speed * left / 3600
        // Reaching 100 % from below 100 %, so the speed is above zero.
        runsOutAt = atReset >= 100 ? now.addingTimeInterval((100 - used) / speed * 3600) : nil
        self.resetsAt = resetsAt
    }

    /// The run-out time on a 5-minute grid, as the texts show it: the forecast isn't more
    /// precise than that.
    var shownRunOut: Date? {
        runsOutAt.map { Date(timeIntervalSinceReferenceDate: ($0.timeIntervalSinceReferenceDate / 300).rounded() * 300) }
    }

    /// The line under the ring: "Runs out ~16:00", "Runs out Thu" or "~83% at reset".
    func caption(now: Date) -> String {
        guard let runOut = shownRunOut else {
            return "~\(min(99, Int(atReset.rounded())))% at reset"
        }
        return "Runs out " + Format.runOutShort(runOut, now: now)
    }

    /// For the tooltip: "At this pace the session runs out around 16:00, 1h 20m before it
    /// resets." nil when on track.
    func sentence(_ name: String, now: Date) -> String? {
        guard let runOut = shownRunOut else { return nil }
        return "At this pace the \(name) runs out \(Format.runOutLong(runOut, now: now)), "
            + "\(Format.countdown(to: resetsAt, now: runOut)) before it resets."
    }
}

extension UsageLevel {
    /// At least yellow when the limit is on course to run out before it resets.
    func raised(runsOut: Bool) -> UsageLevel {
        runsOut && self == .normal ? .high : self
    }
}
