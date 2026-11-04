import Foundation

/// How fast each limit is being used, as one speed: a fading average. What was used, and the
/// time it took, count half as much after the limit's half-life, so the speed follows a change
/// of pace without jumping at every burst. It takes only a few running numbers, which the store
/// saves in UserDefaults, so a restart keeps them.
struct UsagePace: Codable, Equatable {
    /// The running numbers of one limit's current window.
    struct Series: Codable, Equatable {
        var resetsAt: Date?
        var lastSeen = Date.distantPast
        var percent = 0
        /// The percentage points used and the hours passed, both fading. Their ratio is the speed.
        var fadedPercent = 0.0
        var fadedHours = 0.0
    }

    var session = Series()
    var weekly = Series()

    /// Adds the numbers of a refresh.
    mutating func record(_ snapshot: UsageSnapshot, at time: Date) {
        session.record(snapshot.session, limit: .session, at: time)
        weekly.record(snapshot.weekly, limit: .weekly, at: time)
    }

    func series(_ limit: Forecast.Limit) -> Series {
        limit == .session ? session : weekly
    }
}

extension UsagePace.Series {
    /// In % per hour.
    var speed: Double {
        fadedHours > 0 ? fadedPercent / fadedHours : 0
    }

    /// Adds a reading. A new window, with another reset time or a lower percentage (after a
    /// usage-limit reset), starts over from the window's start, so what was used before the
    /// first reading counts too, spread evenly. No reset time means no window.
    mutating func record(_ window: UsageWindow, limit: Forecast.Limit, at time: Date) {
        guard let windowResets = window.resetsAt else {
            self = Self()
            return
        }
        guard time >= lastSeen else { return }   // the clock went back
        // claude.ai's reset times wobble by a few milliseconds from one answer to the next.
        let sameWindow = resetsAt.map { abs($0.timeIntervalSince(windowResets)) < 60 } ?? false
        if !sameWindow || window.percent < percent {
            self = Self(resetsAt: windowResets,
                        lastSeen: min(time, windowResets.addingTimeInterval(-limit.length)),
                        fadedHours: limit.quietStart / 3600)
        }
        let gap = time.timeIntervalSince(lastSeen)
        let kept = pow(0.5, gap / limit.halfLife)
        // The gap's hours once faded; what was used in it is spread evenly over them.
        let hours = (1 - kept) * limit.halfLife / log(2) / 3600
        let used = Double(window.percent - percent)
        fadedPercent = fadedPercent * kept + (gap > 0 ? used * hours / (gap / 3600) : used)
        fadedHours = fadedHours * kept + hours
        percent = window.percent
        lastSeen = time
    }
}
