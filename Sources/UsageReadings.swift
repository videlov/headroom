import Foundation

/// The weekly limit's readings over the last eight days, for the week chart.
/// A reading is kept when the percentage or the window changes; a run of equal readings keeps
/// its first and its last, so the chart shows where usage stood still. The store saves them in
/// UserDefaults: a week is a few hundred readings at most.
struct UsageReadings: Codable, Equatable {
    struct Reading: Codable, Equatable {
        var time: Date
        var percent: Int
        var resetsAt: Date
    }

    private(set) var weekly: [Reading] = []

    /// A week and a day: every reading of the current window stays, with a day to spare.
    static let keptFor: TimeInterval = 8 * 86_400

    /// Adds a refresh's weekly limit. No reset time means no window yet: nothing to place.
    mutating func record(_ window: UsageWindow, at time: Date) {
        guard let resetsAt = window.resetsAt else { return }
        if let last = weekly.last, time < last.time { return }   // the clock went back
        let reading = Reading(time: time, percent: window.percent, resetsAt: resetsAt)
        let count = weekly.count
        if count >= 2, weekly[count - 1].isLike(reading), weekly[count - 2].isLike(reading) {
            weekly[count - 1].time = time
        } else {
            weekly.append(reading)
        }
        let cutoff = time.addingTimeInterval(-Self.keptFor)
        weekly.removeAll { $0.time < cutoff }
    }

    /// The readings of the window that resets at `resetsAt`, from its last start: after a
    /// usage-limit reset, which lowers the percentage, only the readings since, and
    /// `startedOver` says so.
    func window(resettingAt resetsAt: Date) -> (readings: [Reading], startedOver: Bool) {
        let readings = weekly.filter { $0.isSameWindow(resetsAt) }
        let restart = readings.indices.dropFirst().last { readings[$0].percent < readings[$0 - 1].percent }
        return (Array(readings[(restart ?? readings.startIndex)...]), restart != nil)
    }
}

extension UsageReadings.Reading {
    /// claude.ai's reset times wobble by a few milliseconds from one answer to the next.
    func isSameWindow(_ other: Date) -> Bool {
        abs(resetsAt.timeIntervalSince(other)) < 60
    }

    func isLike(_ other: Self) -> Bool {
        percent == other.percent && isSameWindow(other.resetsAt)
    }
}
