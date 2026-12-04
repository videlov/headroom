import SwiftUI

/// Claude Code's running sessions on this account: how many, how many work or wait for an
/// answer, and a row per session with its state and for how long. Hide folds the rows away.
struct SessionsCard: View {
    @ObservedObject var claudeCode: ClaudeCodeStore
    @ObservedObject var prefs: Preferences
    @Environment(\.fixedNow) private var fixedNow

    /// More would make the popup scroll; the rest are counted below them.
    static let maxRows = 8

    var body: some View {
        let sessions = claudeCode.sessions
        if !sessions.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        StateDot(state: Self.headline(sessions))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.title(sessions))
                                .font(.system(size: 12, weight: .semibold))
                            Text(Self.detail(sessions))
                                .font(.system(size: 11))
                                .foregroundColor(Color.secondaryText)
                        }
                        Spacer(minLength: 8)
                        LinkButton(title: prefs.sessionsHidden ? "Show" : "Hide", systemImage: nil) {
                            withAnimation(.easeInOut(duration: 0.15)) { prefs.sessionsHidden.toggle() }
                        }
                    }
                    if !prefs.sessionsHidden {
                        TimelineView(.everyMinute) { context in
                            let now = fixedNow ?? context.date
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(sessions.prefix(Self.maxRows)) { session in
                                    SessionRow(session: session, now: now)
                                }
                                if sessions.count > Self.maxRows {
                                    Text("+\(sessions.count - Self.maxRows) more")
                                        .font(.system(size: 11))
                                        .foregroundColor(Color.secondaryText)
                                        .padding(.leading, 14)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// "3 Claude Code sessions".
    static func title(_ sessions: [ClaudeCode.Session]) -> String {
        "\(sessions.count) Claude Code session\(sessions.count == 1 ? "" : "s")"
    }

    /// "1 busy · 1 waiting", "all idle".
    static func detail(_ sessions: [ClaudeCode.Session]) -> String {
        let busy = sessions.filter { $0.state == .busy }.count
        let waiting = sessions.filter { $0.state == .waiting }.count
        let parts = [busy > 0 ? "\(busy) busy" : nil, waiting > 0 ? "\(waiting) waiting" : nil].compactMap { $0 }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return sessions.count == 1 ? "idle" : "all idle"
    }

    /// The header's dot: a session waiting for an answer first, then one at work.
    static func headline(_ sessions: [ClaudeCode.Session]) -> ClaudeCode.Session.State {
        if sessions.contains(where: { $0.state == .waiting }) { return .waiting }
        if sessions.contains(where: { $0.state == .busy }) { return .busy }
        return .idle
    }
}

/// A session: its name, and what it does since when, "busy · 8m".
private struct SessionRow: View {
    let session: ClaudeCode.Session
    let now: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            StateDot(state: session.state)
            Text(session.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Text("\(session.state.word) · \(Format.elapsed(since: session.since, now: now))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(Color.secondaryText)
                .lineLimit(1)
                .fixedSize()
        }
        .help(help)
    }

    /// "~/repos/headroom · started 09:12".
    private var help: String {
        let folder = session.folder.map { ($0 as NSString).abbreviatingWithTildeInPath }
        let started = session.startedAt.map { "started \(Format.time($0))" }
        return [folder, started].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A session's state as a dot beside its word: the accent color at work, yellow while it waits
/// for an answer, gray when idle.
private struct StateDot: View {
    let state: ClaudeCode.Session.State

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
    }

    private var color: Color {
        switch state {
        case .busy: return .accentColor
        case .waiting: return .usage(.high)
        case .idle, .other: return Color.primary.opacity(0.3)
        }
    }
}
