import Foundation

/// Recent readings of the session and the weekly limit, for the recent speed in Forecast.
/// A value gets a reading when it first shows and one for when it was last seen, so a flat
/// stretch is two readings, and only the span the speed needs is kept. The store saves it in
/// UserDefaults, so a restart keeps the week's last day.
struct UsageHistory: Codable, Equatable {
    struct Reading: Codable, Equatable {
        var time: Date
        var percent: Int
    }

    /// The readings of one limit's current window, oldest first.
    struct Series: Codable, Equatable {
        var resetsAt: Date?
        var readings: [Reading] = []
    }

    var session = Series()
    var weekly = Series()

    /// Adds the numbers of a refresh.
    mutating func record(_ snapshot: UsageSnapshot, at time: Date) {
        session.record(snapshot.session, at: time, keep: Forecast.Limit.session.recentSpan)
        weekly.record(snapshot.weekly, at: time, keep: Forecast.Limit.weekly.recentSpan)
    }

    func series(_ limit: Forecast.Limit) -> Series {
        limit == .session ? session : weekly
    }
}

extension UsageHistory.Series {
    /// Adds a reading. A new window, with another reset time or a lower percentage (after a
    /// usage-limit reset), starts the series over; no reset time means no window.
    mutating func record(_ window: UsageWindow, at time: Date, keep: TimeInterval) {
        guard let windowResets = window.resetsAt else {
            self = Self()
            return
        }
        if let last = readings.last, time < last.time { return }   // the clock went back
        // claude.ai's reset times wobble by a few milliseconds from one answer to the next.
        let sameWindow = resetsAt.map { abs($0.timeIntervalSince(windowResets)) < 60 } ?? false
        if !sameWindow || window.percent < readings.last?.percent ?? 0 {
            self = Self(resetsAt: windowResets)
        }
        let count = readings.count
        if count >= 2, readings[count - 1].percent == window.percent, readings[count - 2].percent == window.percent {
            readings[count - 1].time = time   // the value holds: move its last sighting
        } else {
            readings.append(UsageHistory.Reading(time: time, percent: window.percent))
        }
        // Drop what the speed no longer needs, keeping the reading at or before the cut.
        if let index = readings.lastIndex(where: { $0.time <= time.addingTimeInterval(-keep) }), index > 0 {
            readings.removeFirst(index)
        }
    }

    /// The speed over the last `span` up to the newest reading, in % per hour; nil while the
    /// readings cover less than two thirds of it.
    func speed(over span: TimeInterval) -> Double? {
        guard let first = readings.first, let last = readings.last else { return nil }
        let start = max(first.time, last.time.addingTimeInterval(-span))
        let covered = last.time.timeIntervalSince(start)
        guard covered >= span * 2 / 3 else { return nil }
        return (Double(last.percent) - percent(at: start)) / (covered / 3600)
    }

    /// The percentage at `time`, on the straight line between the readings around it.
    func percent(at time: Date) -> Double {
        guard let next = readings.firstIndex(where: { $0.time >= time }) else {
            return Double(readings.last?.percent ?? 0)
        }
        guard next > 0 else { return Double(readings[next].percent) }
        let (a, b) = (readings[next - 1], readings[next])
        let gap = b.time.timeIntervalSince(a.time)
        let share = gap > 0 ? time.timeIntervalSince(a.time) / gap : 1
        return Double(a.percent) + share * Double(b.percent - a.percent)
    }
}
