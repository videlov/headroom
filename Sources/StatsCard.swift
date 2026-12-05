import AppKit
import SwiftUI

/// How the week is going, in one card: Claude Code's replies today by model, and the weekly
/// limit's course with the forecast to its reset.
struct StatsCard: View {
    @ObservedObject var usage: UsageStore
    @ObservedObject var claudeCode: ClaudeCodeStore
    let snapshot: UsageSnapshot
    @Environment(\.fixedNow) private var fixedNow

    var body: some View {
        let now = fixedNow ?? Date()
        let activity = claudeCode.activity
        let course = WeekCourse(weekly: snapshot.weekly, readings: usage.readings, seenAt: usage.lastUpdated,
                                forecast: usage.forecast(.weekly, now: now), speed: usage.weeklySpeed, now: now)
        if activity != nil || course != nil {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    if let activity {
                        ModelSplit(activity: activity)
                    }
                    if let course {
                        if activity != nil { RowDivider() }
                        WeekChart(course: course, now: now)
                    }
                }
            }
        }
    }
}

// MARK: Models

/// Claude Code's replies today: the count, the failed ones, and a split bar over a row per model.
struct ModelSplit: View {
    let activity: ClaudeCode.Activity

    struct Row: Identifiable, Equatable {
        var name: String
        var family: ClaudeCode.Family?
        var calls: Int
        var id: String { name }
    }

    var body: some View {
        let rows = Self.rows(activity)
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("Today")
                    .font(.system(size: 12, weight: .semibold))
                Text(" · " + Self.summary(activity))
                    .font(.system(size: 11))
                    .foregroundColor(Color.secondaryText)
            }
            if !rows.isEmpty {
                SplitBar(parts: rows.map { (Double($0.calls), Color.model($0.family)) })
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rows) { row in
                        HStack(spacing: 7) {
                            Circle()
                                .fill(Color.model(row.family))
                                .frame(width: 8, height: 8)
                            Text(row.name)
                                .font(.system(size: 12))
                            Spacer()
                            Text("\(row.calls) call\(row.calls == 1 ? "" : "s")")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundColor(Color.secondaryText)
                        }
                    }
                }
            }
        }
        .help("Replies in the transcripts of the Claude Code profiles on this account, since midnight. "
              + "Chats on claude.ai and in the Claude app count towards the limits too.")
    }

    /// "332 calls · 2 failed", "no calls yet".
    static func summary(_ activity: ClaudeCode.Activity) -> String {
        let calls = activity.totalCalls
        var parts = [calls == 0 ? "no calls yet" : "\(calls) call\(calls == 1 ? "" : "s")"]
        if activity.failed > 0 { parts.append("\(activity.failed) failed") }
        return parts.joined(separator: " · ")
    }

    /// A row per family with a color of its own, most calls first; the other models share a
    /// gray row at the end, named after the model when there's one.
    static func rows(_ activity: ClaudeCode.Activity) -> [Row] {
        var families: [ClaudeCode.Family: (names: Set<String>, calls: Int)] = [:]
        var others: (names: Set<String>, calls: Int) = ([], 0)
        for (model, calls) in activity.calls where calls > 0 {
            let name = ClaudeCode.modelName(model)
            if let family = ClaudeCode.family(model) {
                families[family, default: ([], 0)].names.insert(name)
                families[family, default: ([], 0)].calls += calls
            } else {
                others.names.insert(name)
                others.calls += calls
            }
        }
        // Two versions of one family share its color, so they share a row.
        var rows = families.map { family, value in
            Row(name: value.names.count == 1 ? value.names.first! : family.rawValue.capitalized,
                family: family, calls: value.calls)
        }
        rows.sort { ($0.calls, $1.name) > ($1.calls, $0.name) }
        if others.calls > 0 {
            rows.append(Row(name: others.names.count == 1 ? others.names.first! : "Other models",
                            family: nil, calls: others.calls))
        }
        return rows
    }
}

extension Color {
    /// A model family's color. Blue, orange and aqua stay apart for color-blind eyes as well, in
    /// both appearances; a fourth hue wouldn't, so other models are gray.
    static func model(_ family: ClaudeCode.Family?) -> Color {
        guard let family else { return Color.primary.opacity(0.3) }
        return Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch family {
            case .opus: return srgb(dark ? 0x338CED : 0x257DE0)
            case .sonnet: return srgb(dark ? 0xE76624 : 0xF47230)
            case .haiku: return srgb(dark ? 0x00A888 : 0x00B894)
            }
        })
    }

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// One whole split into parts: widths in proportion, 2 pt gaps, round ends. No text: the rows
/// under it carry the numbers.
struct SplitBar: View {
    let parts: [(value: Double, color: Color)]
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let gaps = CGFloat(max(parts.count - 1, 0)) * 2
            let widths = Self.widths(parts.map(\.value), in: geo.size.width - gaps, minimum: height)
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { index in
                    Capsule()
                        .fill(parts[index].color)
                        .frame(width: widths[index])
                }
            }
        }
        .frame(height: height)
    }

    /// The parts' widths in proportion to their values, each at least `minimum` so a small one
    /// still shows; the largest gives up what that takes.
    static func widths(_ values: [Double], in width: CGFloat, minimum: CGFloat) -> [CGFloat] {
        let total = values.reduce(0, +)
        guard total > 0, width > 0 else { return values.map { _ in 0 } }
        var widths = values.map { CGFloat($0 / total) * width }
        let missing = widths.reduce(0) { $0 + max(0, minimum - $1) }
        widths = widths.map { max($0, minimum) }
        if missing > 0, let largest = widths.indices.max(by: { widths[$0] < widths[$1] }) {
            widths[largest] = max(minimum, widths[largest] - missing)
        }
        return widths
    }
}

// MARK: Week

/// The weekly limit's course in its window so far, and where it heads at the current pace.
struct WeekCourse: Equatable {
    struct Point: Equatable {
        var time: Date
        var percent: Double
    }

    /// The window's start and its reset.
    var start: Date
    var end: Date
    /// Oldest first: from the window's start, or from a usage-limit reset, to now.
    var points: [Point]
    /// Where the forecast ends: at 100 % when the limit runs out first, else at the reset.
    var projection: Point?
    var runsOut = false
    /// The forecast's speed in % a day.
    var perDay: Double?
    var level: UsageLevel
}

extension WeekCourse {
    /// nil without a reset time. `seenAt` is when the numbers were fetched.
    init?(weekly: UsageWindow, readings: UsageReadings, seenAt: Date, forecast: Forecast?,
          speed: Double, now: Date) {
        guard let resetsAt = weekly.resetsAt else { return nil }
        let start = resetsAt.addingTimeInterval(-Forecast.Limit.weekly.length)
        let window = readings.window(resettingAt: resetsAt)
        var points = window.readings.map { Point(time: max($0.time, start), percent: Double($0.percent)) }
        // A window starts at 0 %. Before the first reading the line runs straight from there, as
        // if the use had been spread evenly; after a usage-limit reset it starts at the reset.
        if !window.startedOver, points.first.map({ $0.time > start }) ?? true {
            points.insert(Point(time: start, percent: 0), at: 0)
        }
        if let last = points.last, seenAt > last.time {
            points.append(Point(time: min(seenAt, resetsAt), percent: Double(weekly.percent)))
        }
        var projection: Point?
        if let forecast {
            // The forecast starts now; the line holds still since the last reading.
            if let last = points.last, now > last.time {
                points.append(Point(time: min(now, resetsAt), percent: last.percent))
            }
            projection = forecast.runsOutAt.map { Point(time: min($0, resetsAt), percent: 100) }
                ?? Point(time: resetsAt, percent: min(forecast.atReset, 100))
        }
        self.init(start: start, end: resetsAt, points: points, projection: projection,
                  runsOut: forecast?.runsOut == true, perDay: speed > 0 ? speed * 24 : nil,
                  level: UsageLevel(percent: weekly.percent).raised(runsOut: forecast?.runsOut == true))
    }

    /// The chart's tooltip: "Weekly limit at 76%, lately 9.4% a day. At this pace it runs out on
    /// Monday, before it resets on 4 Dec 2026 at 03:00."
    func summary(now: Date) -> String {
        var text = "Weekly limit at \(Int(points.last?.percent ?? 0))%"
        if let perDay { text += ", lately \(Format.percent(perDay)) a day" }
        text += "."
        if let projection {
            let reset = Format.reset(end, includeDate: true)
            text += runsOut
                ? " At this pace it runs out \(Format.runOutLong(projection.time, now: now)), before it resets \(reset)."
                : " At this pace it stands at about \(Int(projection.percent.rounded()))% when it resets \(reset)."
        }
        return text
    }
}

/// The weekly limit from its window's start to its reset: the course so far as a line over a
/// faint wash, the forecast dashed from now, the limit as a hairline at 100 % and, when the
/// forecast reaches it first, a mark at the run-out with its date in bold.
struct WeekChart: View {
    let course: WeekCourse
    let now: Date
    @Environment(\.usageIsStale) private var stale
    @Environment(\.displayScale) private var displayScale

    private static let plotHeight: CGFloat = 64
    private static let labelGap: CGFloat = 5
    /// The least room between two days under the axis.
    private static let labelSpacing: CGFloat = 6
    private static let labelFont = NSFont.systemFont(ofSize: 10)
    private static let boldLabelFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    /// Room for the dots at the plot's edges.
    private static let inset: CGFloat = 5

    var body: some View {
        let color = stale ? Color.gray : Color.usage(course.level)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("This week")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let perDay = course.perDay {
                    Text("Pace: \(Format.percent(perDay)) a day")
                        .font(.system(size: 11))
                        .foregroundColor(Color.secondaryText)
                }
            }
            GeometryReader { geo in
                chart(width: geo.size.width, color: color)
            }
            .frame(height: Self.plotHeight + Self.labelGap + ceil(Self.labelFont.boundingRectForFont.height))
        }
        .help(course.summary(now: now))
    }

    private func chart(width: CGFloat, color: Color) -> some View {
        let plot = CGRect(x: Self.inset, y: Self.inset,
                          width: max(width - 2 * Self.inset, 1), height: Self.plotHeight - Self.inset)
        let span = max(course.end.timeIntervalSince(course.start), 1)
        func place(_ point: WeekCourse.Point) -> CGPoint {
            CGPoint(x: plot.minX + CGFloat(min(max(point.time.timeIntervalSince(course.start) / span, 0), 1)) * plot.width,
                    y: plot.maxY - CGFloat(min(max(point.percent, 0), 100) / 100) * plot.height)
        }
        let line = course.points.map(place)
        let target = course.projection.map(place)
        let hairline = 1 / displayScale
        return ZStack(alignment: .topLeading) {
            // The limit and the baseline.
            Path { path in
                path.move(to: CGPoint(x: plot.minX, y: plot.minY))
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.minY))
                path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
            }
            .stroke(Color.primary.opacity(0.2), lineWidth: hairline)
            Text("100%")
                .font(.system(size: 10))
                .foregroundColor(Color.secondaryText)
                .offset(x: plot.minX, y: plot.minY + 3)
            if let first = line.first, let last = line.last {
                Path { path in
                    path.move(to: CGPoint(x: first.x, y: plot.maxY))
                    path.addLines(line)
                    path.addLine(to: CGPoint(x: last.x, y: plot.maxY))
                    path.closeSubpath()
                }
                .fill(color.opacity(0.15))
                Path { path in path.addLines(line) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let target, let last = line.last {
                if course.runsOut {
                    Path { path in
                        path.move(to: CGPoint(x: target.x, y: plot.minY))
                        path.addLine(to: CGPoint(x: target.x, y: plot.maxY))
                    }
                    .stroke(Color.primary.opacity(0.35), lineWidth: hairline)
                }
                Path { path in
                    path.move(to: last)
                    path.addLine(to: target)
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
                dot(at: target, color: color)
            }
            if let last = line.last {
                dot(at: last, color: color)
            }
            axisLabels(width: width, top: Self.plotHeight + Self.labelGap,
                       runOutX: course.runsOut ? target?.x : nil)
        }
    }

    private func dot(at point: CGPoint, color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .position(point)
    }

    /// The window's first and last day under its ends, always, and the run-out's day in bold
    /// under its mark, moved aside as far as it must to stay clear of them. When the limit runs
    /// out on the first or last day, that day is in bold instead. Without room between them the
    /// run-out's day is left out; its mark stays.
    private func axisLabels(width: CGFloat, top: CGFloat, runOutX: CGFloat?) -> some View {
        let first = Format.shortDate(course.start)
        let last = Format.shortDate(course.end)
        let runOutDay = runOutX == nil ? nil : course.projection.map { Format.shortDate($0.time) }
        let firstBold = runOutDay == first
        let lastBold = runOutDay == last
        let firstWidth = Self.width(first, firstBold ? Self.boldLabelFont : Self.labelFont)
        let lastWidth = Self.width(last, lastBold ? Self.boldLabelFont : Self.labelFont)
        let runOutMinX = runOutX.flatMap { x in
            runOutDay.flatMap { day in
                firstBold || lastBold ? nil
                    : Self.runOutLabelX(mark: x, textWidth: Self.width(day, Self.boldLabelFont), width: width,
                                        firstWidth: firstWidth, lastWidth: lastWidth)
            }
        }
        return ZStack(alignment: .topLeading) {
            label(first, bold: firstBold).offset(x: 0, y: top)
            label(last, bold: lastBold).offset(x: width - lastWidth, y: top)
            if let runOutDay, let runOutMinX {
                label(runOutDay, bold: true).offset(x: runOutMinX, y: top)
            }
        }
    }

    /// Where the run-out's day starts: centered under its mark at `x`, but at least
    /// `labelSpacing` clear of the first and last days; nil when there is no room between them.
    static func runOutLabelX(mark x: CGFloat, textWidth: CGFloat, width: CGFloat,
                             firstWidth: CGFloat, lastWidth: CGFloat) -> CGFloat? {
        let lowest = firstWidth + labelSpacing
        let highest = width - lastWidth - labelSpacing - textWidth
        guard lowest <= highest else { return nil }
        return min(max(x - textWidth / 2, lowest), highest)
    }

    private func label(_ text: String, bold: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 10, weight: bold ? .semibold : .regular))
            .foregroundColor(bold ? Color.primary : Color.secondaryText)
            .fixedSize()
    }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width)
    }
}
