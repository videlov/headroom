import Foundation

/// Whether a limit lasts until it resets if usage goes on as it has. Two speeds are carried
/// to the reset: the average since the window began, which needs no history, and the recent
/// one from the readings Headroom keeps (UsageHistory). Both reaching 100 % before the reset
/// is "runs out", one of them "may run out", neither "on track".
struct Forecast: Equatable {
    enum Limit: String {
        case session, weekly

        /// From the window's start to its reset.
        var length: TimeInterval { self == .session ? 5 * 3600 : 7 * 86_400 }
        /// No forecast this early in a window, where one burst would decide it.
        var settling: TimeInterval { self == .session ? 20 * 60 : 12 * 3600 }
        /// How far back the recent speed looks.
        var recentSpan: TimeInterval { self == .session ? 30 * 60 : 24 * 3600 }
    }

    enum Verdict: Equatable {
        case onTrack, mayRunOut, runsOut
    }

    /// Below this a forecast says little.
    static let minimumPercent = 10

    var verdict: Verdict
    /// Where the limit would stand at the reset, at the slower and at the faster speed, in %.
    var atReset: ClosedRange<Double>
    /// When the faster speed reaches 100 %; nil when on track.
    var runsOutAt: Date?
    var resetsAt: Date
}

extension Forecast {
    /// `recentSpeed` in % per hour, nil while there are too few readings. Returns nil where a
    /// forecast would mean little: no reset time, used up, below `minimumPercent`, or early
    /// in the window.
    init?(_ window: UsageWindow, limit: Limit, recentSpeed: Double?, now: Date) {
        guard let resetsAt = window.resetsAt, resetsAt > now,
              window.percent >= Self.minimumPercent, window.percent < 100 else { return nil }
        // Compared in seconds, which stay exact; the speeds are per hour.
        let left = resetsAt.timeIntervalSince(now)
        let elapsed = limit.length - left
        guard elapsed >= limit.settling else { return nil }
        let used = Double(window.percent)
        var speeds = [used / (elapsed / 3600)]
        if let recentSpeed { speeds.append(max(0, recentSpeed)) }
        let ends = speeds.map { used + $0 * left / 3600 }
        let reaching = ends.filter { $0 >= 100 }.count
        verdict = reaching == speeds.count ? .runsOut : reaching > 0 ? .mayRunOut : .onTrack
        atReset = ends.min()!...ends.max()!
        // Not on track, so the faster speed is above zero.
        runsOutAt = verdict == .onTrack ? nil : now.addingTimeInterval((100 - used) / speeds.max()! * 3600)
        self.resetsAt = resetsAt
    }

    /// The run-out time on a 5-minute grid, as the texts show it: the forecast isn't more
    /// precise than that.
    var shownRunOut: Date? {
        runsOutAt.map { Date(timeIntervalSinceReferenceDate: ($0.timeIntervalSinceReferenceDate / 300).rounded() * 300) }
    }

    /// The line under the ring: "Runs out ~16:00", "May run out Thu" or "~83% at reset".
    func caption(now: Date) -> String {
        guard let runOut = shownRunOut else {
            return "~\(min(99, Int(atReset.upperBound.rounded())))% at reset"
        }
        return (verdict == .runsOut ? "Runs out " : "May run out ") + Format.runOutShort(runOut, now: now)
    }

    /// For the tooltip: "At this pace the session runs out around 16:00, 1h 20m before it
    /// resets." nil when on track.
    func sentence(_ name: String, now: Date) -> String? {
        guard let runOut = shownRunOut else { return nil }
        return "At this pace the \(name) \(verdict == .runsOut ? "runs out" : "may run out") "
            + "\(Format.runOutLong(runOut, now: now)), \(Format.countdown(to: resetsAt, now: runOut)) before it resets."
    }
}

extension UsageLevel {
    /// At least yellow when the limit is on course to run out before it resets.
    func raised(runsOut: Bool) -> UsageLevel {
        runsOut && self == .normal ? .high : self
    }
}
