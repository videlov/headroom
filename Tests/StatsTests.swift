import Foundation

// Tests for the week's statistics: the weekly readings, the week chart's
// course, and what Headroom reads from Claude Code's files.

@MainActor func testReadings() {
    let resets = now + 3 * 86_400   // the window began four days ago
    var readings = UsageReadings()
    readings.record(UsageWindow(percent: 10, resetsAt: resets), at: now - 3600)
    readings.record(UsageWindow(percent: 10, resetsAt: resets), at: now - 3000)
    readings.record(UsageWindow(percent: 10, resetsAt: resets + 0.004), at: now - 2400)
    checkEqual(readings.weekly.map(\.time), [now - 3600, now - 2400], "a run of equal readings keeps its first and its last")
    readings.record(UsageWindow(percent: 12, resetsAt: resets), at: now - 1800)
    readings.record(UsageWindow(percent: 14, resetsAt: resets), at: now - 2000)
    checkEqual(readings.weekly.map(\.percent), [10, 10, 12], "a reading from before the last one is left out")
    readings.record(UsageWindow(percent: 5, resetsAt: nil), at: now)
    checkEqual(readings.weekly.count, 3, "no reset time, no reading")

    var old = UsageReadings()
    old.record(UsageWindow(percent: 90, resetsAt: resets - 7 * 86_400), at: now - 8 * 86_400 - 60)
    old.record(UsageWindow(percent: 2, resetsAt: resets), at: now)
    checkEqual(old.weekly.map(\.percent), [2], "readings older than eight days go")

    var restarted = UsageReadings()
    restarted.record(UsageWindow(percent: 40, resetsAt: resets - 7 * 86_400), at: now - 5 * 86_400)
    restarted.record(UsageWindow(percent: 60, resetsAt: resets), at: now - 2 * 86_400)
    restarted.record(UsageWindow(percent: 5, resetsAt: resets), at: now - 86_400)
    restarted.record(UsageWindow(percent: 9, resetsAt: resets), at: now)
    let window = restarted.window(resettingAt: resets)
    checkEqual(window.readings.map(\.percent), [5, 9], "after a usage-limit reset, the window's readings start there")
    check(window.startedOver, "and say so")
    check(!readings.window(resettingAt: resets).startedOver, "a window without a reset doesn't")
}

@MainActor func testStoreReadings() {
    let resets = now + 3 * 86_400
    let defaults = freshDefaults()
    let prefs = Preferences(defaults: defaults)
    let store = UsageStore(prefs: prefs, defaults: defaults, cookie: "sessionKey=x", notify: { _, _ in })
    store.apply(usage: .success(makeSnapshot(session: 5, weekly: 20, weeklyResets: resets)),
                extra: nil, credits: nil, resets: nil, now: now - 3600)
    store.apply(usage: .success(makeSnapshot(session: 9, weekly: 24, weeklyResets: resets)),
                extra: nil, credits: nil, resets: nil, now: now)
    checkEqual(store.readings.weekly.map(\.percent), [20, 24], "the store records the weekly limit at each refresh")
    store.apply(usage: .failure(ClaudeAPI.Failure.sessionEnded), extra: nil, credits: nil, resets: nil, now: now + 60)
    checkEqual(store.readings.weekly.count, 2, "a failed refresh records nothing")
    let again = UsageStore(prefs: prefs, defaults: defaults, cookie: "sessionKey=x", notify: { _, _ in })
    checkEqual(again.readings, store.readings, "the readings outlast a restart")
}

@MainActor func testWeekCourse() {
    let resets = now + 3 * 86_400
    let start = now - 4 * 86_400
    var readings = UsageReadings()
    readings.record(UsageWindow(percent: 80, resetsAt: resets - 7 * 86_400), at: now - 5 * 86_400)
    readings.record(UsageWindow(percent: 10, resetsAt: resets), at: now - 3 * 86_400)
    readings.record(UsageWindow(percent: 30, resetsAt: resets), at: now - 86_400)
    readings.record(UsageWindow(percent: 40, resetsAt: resets), at: now)
    let weekly = UsageWindow(percent: 40, resetsAt: resets)
    let forecast = Forecast(weekly, limit: .weekly, speed: 1, now: now)
    checkEqual(forecast?.runsOutAt, now + 60 * 3600, "the sample forecast: 60 % more at 1 % an hour")

    guard let course = WeekCourse(weekly: weekly, readings: readings, seenAt: now, forecast: forecast, speed: 1, now: now) else {
        check(false, "a course for a window with a reset time")
        return
    }
    checkEqual(course.start, start, "the chart begins at the window's start")
    checkEqual(course.end, resets, "and ends at its reset")
    checkEqual(course.points.map(\.time), [start, now - 3 * 86_400, now - 86_400, now],
               "from 0 % at the start through the window's readings; the last window's left out")
    checkEqual(course.points.map(\.percent), [0, 10, 30, 40], "the percentages")
    checkEqual(course.projection, WeekCourse.Point(time: now + 60 * 3600, percent: 100), "the forecast ends where it runs out")
    check(course.runsOut, "and says so")
    checkEqual(course.perDay, 24, "the pace in % a day")
    checkEqual(course.level, .high, "a limit that runs out is yellow, as in the ring")
    checkEqual(course.summary(now: now),
               "Weekly limit at 40%, lately 24% a day. At this pace it runs out on Sunday, before it resets on 18 Jan 2027 at 09:00.",
               "the chart's tooltip")

    let later = now + 3600
    let lasting = Forecast(weekly, limit: .weekly, speed: 0.2, now: later)
    let quiet = WeekCourse(weekly: weekly, readings: readings, seenAt: now, forecast: lasting, speed: 0.2, now: later)
    checkEqual(quiet?.points.last, WeekCourse.Point(time: later, percent: 40), "the line holds still from the last reading to now")
    checkClose(quiet?.projection?.percent, 40 + 0.2 * 71, "a forecast that lasts ends at the reset", within: 0.001)
    checkEqual(quiet?.projection?.time, resets, "at the reset time")
    checkEqual(quiet?.level, .normal, "green")

    let stale = WeekCourse(weekly: weekly, readings: readings, seenAt: now, forecast: nil, speed: 1, now: later)
    checkEqual(stale?.points.last?.time, now, "without a forecast the line ends at the last reading")
    checkEqual(stale?.projection, nil, "and nothing is projected")

    var reset = UsageReadings()
    reset.record(UsageWindow(percent: 60, resetsAt: resets), at: now - 2 * 86_400)
    reset.record(UsageWindow(percent: 5, resetsAt: resets), at: now - 86_400)
    reset.record(UsageWindow(percent: 9, resetsAt: resets), at: now)
    checkEqual(WeekCourse(weekly: UsageWindow(percent: 9, resetsAt: resets), readings: reset, seenAt: now, forecast: nil,
                          speed: 0, now: now)?.points.map(\.percent),
               [5, 9], "after a usage-limit reset the line starts there, not at 0 %")
    checkEqual(WeekCourse(weekly: UsageWindow(percent: 9, resetsAt: nil), readings: reset, seenAt: now, forecast: nil,
                          speed: 0, now: now), nil, "no reset time, no course")
    checkEqual(WeekCourse(weekly: UsageWindow(percent: 0, resetsAt: resets), readings: UsageReadings(), seenAt: now,
                          forecast: nil, speed: 0, now: now)?.points,
               [WeekCourse.Point(time: start, percent: 0), WeekCourse.Point(time: now, percent: 0)],
               "before the first reading: from the start to the numbers on screen")
}

@MainActor func testModels() {
    checkEqual(ClaudeCode.modelName("claude-opus-5-5"), "Opus 5.5", "a current model")
    checkEqual(ClaudeCode.modelName("claude-sonnet-4-20250514"), "Sonnet 4", "a dated one")
    checkEqual(ClaudeCode.modelName("claude-3-5-sonnet-20241022"), "Sonnet 3.5", "the old order")
    checkEqual(ClaudeCode.modelName("us.anthropic.claude-opus-4-5-20251101-v1:0"), "Opus 4.5", "on Bedrock")
    checkEqual(ClaudeCode.modelName("claude-haiku-4-5@20251001"), "Haiku 4.5", "on Vertex AI")
    checkEqual(ClaudeCode.modelName("claude-opus-4-6[1m]"), "Opus 4.6", "with a context suffix")
    checkEqual(ClaudeCode.modelName("claude-fable-5-2"), "Fable 5.2", "Fable")
    checkEqual(ClaudeCode.modelName("gpt-5"), "gpt-5", "other names stay")
    checkEqual(ClaudeCode.family("claude-sonnet-5-5"), .sonnet, "a family with a color")
    checkEqual(ClaudeCode.family("claude-fable-5-2"), nil, "Fable has none")

    let activity = ClaudeCode.Activity(calls: ["claude-opus-5-5": 205, "claude-sonnet-5-5": 127, "claude-haiku-5-5": 18,
                                               "claude-opus-4-6": 5, "claude-fable-5-2": 3],
                                       failed: 2)
    checkEqual(ModelSplit.rows(activity), [
        ModelSplit.Row(name: "Opus", family: .opus, calls: 210),
        ModelSplit.Row(name: "Sonnet 5.5", family: .sonnet, calls: 127),
        ModelSplit.Row(name: "Haiku 5.5", family: .haiku, calls: 18),
        ModelSplit.Row(name: "Fable 5.2", family: nil, calls: 3),
    ], "a row per family, most calls first, two Opus versions in one, the rest last")
    checkEqual(ModelSplit.rows(ClaudeCode.Activity(calls: ["claude-fable-5-2": 3, "mystery": 2])),
               [ModelSplit.Row(name: "Other models", family: nil, calls: 5)], "several other models share a row")
    checkEqual(ModelSplit.summary(activity), "358 calls · 2 failed", "the count")
    checkEqual(ModelSplit.summary(ClaudeCode.Activity(calls: ["claude-opus-5-5": 1])), "1 call", "one call")
    checkEqual(ModelSplit.summary(ClaudeCode.Activity()), "no calls yet", "none")
    checkEqual(ModelSplit.summary(ClaudeCode.Activity(failed: 3)), "no calls yet · 3 failed", "only failures")

    checkEqual(SplitBar.widths([205, 127, 18], in: 350, minimum: 6).map { ($0 * 100).rounded() / 100 }, [205, 127, 18],
               "widths in proportion")
    checkEqual(SplitBar.widths([1000, 1], in: 100, minimum: 6).map { ($0 * 100).rounded() / 100 }, [94, 6],
               "a small part keeps the minimum; the largest gives it up")
    checkEqual(SplitBar.widths([0, 0], in: 100, minimum: 6), [0, 0], "nothing to split")
}

@MainActor func testSessions() {
    let file = json("""
    {"pid": 39274, "sessionId": "4e1c", "cwd": "/Users/someone/repos/headroom", "startedAt": 1796381613316,
     "procStart": "Fri Dec  4 10:53:33 2026", "kind": "interactive", "name": "claude-d4", "nameSource": "derived",
     "status": "busy", "updatedAt": 1796384315517, "statusUpdatedAt": 1796384315000}
    """)
    let session = ClaudeCode.Session(json: file)
    checkEqual(session?.pid, 39274, "the pid")
    checkEqual(session?.id, "4e1c", "the session's id")
    checkEqual(session?.name, "claude-d4", "its name")
    checkEqual(session?.folder, "/Users/someone/repos/headroom", "its folder")
    checkEqual(session?.state, .busy, "its state")
    checkEqual(session?.since, Date(timeIntervalSince1970: 1_796_384_315), "since when, from milliseconds")
    checkEqual(session?.startedAt, Date(timeIntervalSince1970: 1_796_381_613.316), "when it started")
    checkEqual(session?.processStart, Date(timeIntervalSince1970: 1_796_381_613), "its process's start, in UTC")
    let unnamed = ClaudeCode.Session(json: json(#"{"pid": 7, "cwd": "/tmp/project", "status": "waiting"}"#))
    checkEqual(unnamed?.name, "project", "without a name: the folder's")
    checkEqual(unnamed?.state, .waiting, "waiting for an answer")
    checkEqual(unnamed?.since, .distantPast, "no times, no age")
    checkEqual(ClaudeCode.Session(json: json(#"{"pid": 8, "status": "compacting"}"#))?.state, .other("compacting"),
               "a state Headroom doesn't know yet")
    checkEqual(ClaudeCode.Session(json: json(#"{"sessionId": "x"}"#)), nil, "no pid, no session")

    let me = ClaudeCode.Session(id: "me", pid: getpid(), name: "tests", folder: nil, state: .busy, since: now,
                                startedAt: nil, processStart: nil)
    check(ClaudeCode.isRunning(me), "this process runs")
    check(ClaudeCode.isRunning(ClaudeCode.Session(id: "me", pid: getpid(), name: "tests", folder: nil, state: .busy,
                                                  since: now, startedAt: Date(), processStart: nil)),
          "and started about now")
    check(!ClaudeCode.isRunning(ClaudeCode.Session(id: "me", pid: getpid(), name: "tests", folder: nil, state: .busy,
                                                   since: now, startedAt: Date() - 86_400, processStart: Date() - 86_400)),
          "a pid that a newer process has since")
    check(!ClaudeCode.isRunning(ClaudeCode.Session(id: "gone", pid: Int32.max, name: "gone", folder: nil, state: .idle,
                                                   since: now, startedAt: nil, processStart: nil)),
          "a pid that no process has")

    func inState(_ state: ClaudeCode.Session.State) -> ClaudeCode.Session {
        ClaudeCode.Session(id: "\(state)", pid: 1, name: "x", folder: nil, state: state, since: now, startedAt: nil,
                           processStart: nil)
    }
    let three = [inState(.idle), inState(.busy), inState(.waiting)]
    checkEqual(SessionsCard.title(three), "3 sessions open", "the count")
    checkEqual(SessionsCard.title([inState(.idle)]), "1 session open", "one")
    checkEqual(SessionsCard.summary(three), "3 sessions open · 1 busy · 1 waiting", "one line")
    checkEqual(SessionsCard.summary([inState(.idle)]), "1 session open · idle", "one line, one idle")
    checkEqual(SessionsCard.detail(three), "1 busy · 1 waiting", "what they do")
    checkEqual(SessionsCard.detail([inState(.idle), inState(.idle)]), "all idle", "nothing to do")
    checkEqual(SessionsCard.detail([inState(.idle)]), "idle", "one idle")
    checkEqual(SessionsCard.headline(three), .waiting, "the header's dot: one waiting first")
    checkEqual(SessionsCard.headline([inState(.idle), inState(.busy)]), .busy, "then one at work")

    checkEqual(Format.elapsed(since: now - 30, now: now), "<1m", "less than a minute")
    checkEqual(Format.elapsed(since: now - 8 * 60 - 59, now: now), "8m", "minutes, rounded down")
    checkEqual(Format.elapsed(since: now - 85 * 60, now: now), "1h 25m", "hours and minutes")
    checkEqual(Format.elapsed(since: now - 39 * 3600 - 600, now: now), "1d 15h", "days and hours")
    checkEqual(Format.percent(6.14), "6.1%", "a small pace with a decimal")
    checkEqual(Format.percent(9.96), "10%", "from 10 without")
    checkEqual(Format.percent(14.4), "14%", "a larger one")
    checkEqual(Format.shortDate(now), "15. Jan", "a day in the week chart")
}

/// A home folder with three Claude Code profiles, two logged in to "org-a".
@MainActor func testClaudeCodeStore() async {
    let fileManager = FileManager.default
    let home = fileManager.temporaryDirectory.appendingPathComponent("headroom-tests-\(UUID().uuidString)", isDirectory: true)
    defer { try? fileManager.removeItem(at: home) }
    func write(_ text: String, _ path: String) {
        let url = home.appendingPathComponent(path)
        try! fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: url)
    }
    func append(_ text: String, _ path: String) {
        let handle = try! FileHandle(forWritingTo: home.appendingPathComponent(path))
        handle.seekToEndOfFile()
        handle.write(Data(text.utf8))
        try! handle.close()
    }
    // Times as Claude Code writes them: now, and a reply from yesterday.
    let clock = Date()
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let today = formatter.string(from: clock)
    let yesterday = formatter.string(from: Calendar.current.startOfDay(for: clock) - 3600)
    func reply(_ id: String, _ model: String, time: String? = nil, extra: String = "") -> String {
        #"{"parentUuid":"p","type":"assistant","timestamp":"\#(time ?? today)","requestId":"req_\#(id)"\#(extra),"message":{"id":"\#(id)","model":"\#(model)","role":"assistant","content":[{"type":"text","text":"ok"}]}}"#
            + "\n"
    }

    write(#"{"numStartups": 3, "oauthAccount": {"organizationUuid": "ORG-A"}}"#, ".claude.json")
    write(#"{"oauthAccount": {"organizationUuid": "org-a"}}"#, ".claude-personal/.claude.json")
    write(#"{"oauthAccount": {"organizationUuid": "org-b"}}"#, ".claude-work/.claude.json")
    write("{}", ".claude-other/settings.json")   // no login
    write("not a profile", ".claude-notes.txt")

    write(#"{"pid": 100, "name": "default", "status": "busy", "startedAt": 1796381000000}"#, ".claude/sessions/100.json")
    write(#"{"pid": 200, "name": "personal", "status": "idle", "startedAt": 1796380000000}"#, ".claude-personal/sessions/200.json")
    write(#"{"pid": 300, "name": "ended", "status": "idle"}"#, ".claude-personal/sessions/300.json")
    write("secret", ".claude-personal/sessions/200.0123abcd.key")
    write(#"{"pid": 400, "name": "work", "status": "busy"}"#, ".claude-work/sessions/400.json")

    write(#"{"type":"user","timestamp":"\#(today)","message":{"role":"user","content":"hi"}}"# + "\n"
          + reply("msg_1", "claude-opus-5-5")
          + reply("msg_1", "claude-opus-5-5")   // the reply's next part
          + reply("msg_0", "claude-opus-5-5", time: yesterday)
          + reply("msg_s", "<synthetic>")
          + reply("msg_e", "<synthetic>", extra: #","isApiErrorMessage":true,"uuid":"u-1""#)
          + reply("msg_2", "claude-sonnet-5-5"),
          ".claude/projects/-Users-someone-repos-a/s1.jsonl")
    write(reply("msg_1", "claude-opus-5-5")   // copied by a resumed session
          + #"{"type":"assistant","timestamp":"\#(today)","message":{"id":"msg_3","model":"claude-haiku-5-5""#,
          ".claude-personal/projects/-Users-someone-b/s2.jsonl")
    write(reply("msg_4", "claude-haiku-5-5"), ".claude-personal/projects/-Users-someone-b/s2/subagents/agent-1.jsonl")
    write(reply("msg_w", "claude-opus-5-5"), ".claude-work/projects/-Users-someone-w/s3.jsonl")

    let profiles = ClaudeCode.profiles(home: home)
    checkEqual(profiles.map(\.folder.lastPathComponent), [".claude", ".claude-other", ".claude-personal", ".claude-work"],
               "the profiles: ~/.claude and the ~/.claude-* folders")
    checkEqual(profiles.map(\.organizationID), ["ORG-A", nil, "org-a", "org-b"],
               "~/.claude's login is in ~/.claude.json, the others' in their folders")

    let running: Set<Int32> = [100, 200, 400]
    let store = ClaudeCodeStore(home: home, isRunning: { running.contains($0.pid) })
    store.refresh(organization: "org-A")
    checkEqual(store.sessions.map(\.name), ["personal", "default"],
               "the running sessions of the organization's profiles, oldest first")
    await store.finishCounting()
    checkEqual(store.activity, ClaudeCode.Activity(calls: ["claude-opus-5-5": 1, "claude-sonnet-5-5": 1,
                                                           "claude-haiku-5-5": 1],
                                                   failed: 1),
               "today's replies once each, the failed one apart; not yesterday's, the synthetic one, the other organization's or a line still being written")

    append("}}\n" + reply("msg_5", "claude-sonnet-5-5"), ".claude-personal/projects/-Users-someone-b/s2.jsonl")
    store.refresh(organization: "org-a")
    store.refresh(organization: "org-a")   // during the count: one more after it
    await store.finishCounting()
    checkEqual(store.activity?.calls, ["claude-opus-5-5": 1, "claude-sonnet-5-5": 2, "claude-haiku-5-5": 2],
               "the lines added since, the finished one too")

    store.refresh(organization: "org-c")
    checkEqual(store.sessions, [], "no profile in the organization: no sessions")
    checkEqual(store.activity, nil, "and no count")
    await store.finishCounting()
    checkEqual(store.activity, nil, "a count under way doesn't bring it back")
    store.refresh(organization: nil)
    checkEqual(store.sessions, [], "no organization yet: nothing")
}

@MainActor func testWeekChartLabels() {
    // A chart 280 wide whose first and last days take 30 and 34, with a run-out day 30 wide.
    func x(_ mark: CGFloat, width: CGFloat = 280) -> CGFloat? {
        WeekChart.runOutLabelX(mark: mark, textWidth: 30, width: width, firstWidth: 30, lastWidth: 34)
    }
    checkEqual(x(140), 125, "the run-out's day centered under its mark")
    checkEqual(x(231), 210, "moved left, clear of the last day")
    checkEqual(x(10), 36, "moved right, clear of the first day")
    checkEqual(x(50, width: 70), nil, "no room between the first and last days")
}
