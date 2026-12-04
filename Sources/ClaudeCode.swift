import Darwin
import Foundation

/// Claude Code on this Mac, read from its own files: the profiles (configuration folders), the
/// sessions running in them and today's replies in their transcripts. Headroom reads only what
/// it shows: each session's name and state, and each reply's model, time and whether it failed.
enum ClaudeCode {
    /// A configuration folder: ~/.claude, or one CLAUDE_CONFIG_DIR names, such as ~/.claude-work.
    struct Profile: Equatable {
        var folder: URL
        /// The claude.ai organization it's logged in to; nil with an API key or no login.
        var organizationID: String?
    }

    /// A running session, from the file Claude Code keeps for it in the profile's sessions folder.
    struct Session: Equatable, Identifiable {
        enum State: Equatable {
            case busy, idle
            case waiting   // for the user: a permission prompt, a question
            case other(String)
        }

        var id: String
        var pid: Int32
        var name: String
        /// The folder it works in.
        var folder: String?
        var state: State
        /// When it took its state.
        var since: Date
        var startedAt: Date?
        /// When its process started, to the second.
        var processStart: Date?
    }

    /// Today's replies: per model as the API names it ("claude-opus-5-5"), and the requests
    /// that failed (Claude Code's own error messages, such as a reached limit).
    struct Activity: Equatable {
        var calls: [String: Int] = [:]
        var failed = 0

        var totalCalls: Int { calls.values.reduce(0, +) }
    }

    /// The model families with a color of their own in the popup.
    enum Family: String, CaseIterable {
        case opus, sonnet, haiku
    }
}

// MARK: Profiles

extension ClaudeCode {
    /// The profiles in `home`: ~/.claude, whose login is in ~/.claude.json, and every
    /// ~/.claude-* folder, whose login is in its own .claude.json.
    static func profiles(home: URL, organizationID: (URL) -> String? = organizationID(login:)) -> [Profile] {
        let fileManager = FileManager.default
        let names = (try? fileManager.contentsOfDirectory(atPath: home.path)) ?? []
        return names.sorted().compactMap { name in
            guard name == ".claude" || name.hasPrefix(".claude-") else { return nil }
            let folder = home.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            let login = name == ".claude"
                ? home.appendingPathComponent(".claude.json")
                : folder.appendingPathComponent(".claude.json")
            return Profile(folder: folder, organizationID: organizationID(login))
        }
    }

    /// The organization in a profile's .claude.json: `oauthAccount.organizationUuid`.
    static func organizationID(login file: URL) -> String? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let account = json["oauthAccount"] as? [String: Any] else { return nil }
        return account["organizationUuid"] as? String
    }
}

// MARK: Sessions

extension ClaudeCode {
    /// The sessions recorded in a profile's sessions folder whose process still runs.
    static func sessions(in folder: URL, isRunning: (Session) -> Bool) -> [Session] {
        let directory = folder.appendingPathComponent("sessions", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { file in
                guard let data = try? Data(contentsOf: file),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                return Session(json: json)
            }
            .filter(isRunning)
    }

    /// Whether a session's process still runs: its pid belongs to a process that started when
    /// the file says, within two minutes. A session that ended without removing its file
    /// leaves a pid that macOS may have given to another process since.
    static func isRunning(_ session: Session) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(session.pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        let start = TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
        let recorded = [session.processStart, session.startedAt].compactMap { $0 }
        return recorded.isEmpty || recorded.contains { abs($0.timeIntervalSince1970 - start) < 120 }
    }
}

extension ClaudeCode.Session {
    /// From a session file: `{"pid": 39274, "sessionId": "…", "cwd": "/Users/…/headroom",
    /// "startedAt": 1796381613316, "procStart": "Fri Dec  4 10:53:33 2026", "name": "claude-d4",
    /// "status": "idle", "statusUpdatedAt": 1796382962465, …}`, with times in milliseconds
    /// and the process's start as `ps -o lstart` gives it in UTC.
    init?(json: [String: Any]) {
        guard let number = JSON.int(json["pid"]), number > 0, let pid = Int32(exactly: number) else { return nil }
        func date(_ key: String) -> Date? {
            (json[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        }
        self.pid = pid
        id = json["sessionId"] as? String ?? String(pid)
        folder = (json["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let folderName = folder.map { URL(fileURLWithPath: $0).lastPathComponent }
        name = [json["name"] as? String, folderName].compactMap { $0 }.first { !$0.isEmpty } ?? "Session \(pid)"
        state = State(json["status"] as? String)
        startedAt = date("startedAt")
        processStart = (json["procStart"] as? String).flatMap {
            Self.processStartFormat.date(from: $0.split(separator: " ").joined(separator: " "))
        }
        since = date("statusUpdatedAt") ?? date("updatedAt") ?? startedAt ?? .distantPast
    }

    private static let processStartFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter
    }()
}

extension ClaudeCode.Session.State {
    init(_ status: String?) {
        switch status {
        case "busy": self = .busy
        case "waiting": self = .waiting
        case "idle", nil, "": self = .idle
        case let other?: self = .other(other)
        }
    }

    var word: String {
        switch self {
        case .busy: return "busy"
        case .idle: return "idle"
        case .waiting: return "waiting"
        case .other(let status): return status
        }
    }
}

// MARK: Models

extension ClaudeCode {
    /// A model as people say it: "claude-opus-5-5" → "Opus 5.5". Older and cloud names work
    /// too: "claude-3-5-sonnet-20241022" → "Sonnet 3.5",
    /// "us.anthropic.claude-opus-4-5-20251101-v1:0" → "Opus 4.5". Other names stay as they are.
    static func modelName(_ id: String) -> String {
        guard let (family, version) = parse(id) else { return id }
        let name = family.prefix(1).uppercased() + family.dropFirst()
        return version.isEmpty ? name : "\(name) \(version)"
    }

    static func family(_ id: String) -> Family? {
        parse(id).flatMap { Family(rawValue: $0.family) }
    }

    private static func parse(_ id: String) -> (family: String, version: String)? {
        let lowered = id.lowercased()
        guard let claude = lowered.range(of: "claude-", options: .backwards) else { return nil }
        let name = lowered[claude.upperBound...].prefix { !"[@:".contains($0) }
        var family: String?
        var version: [Substring] = []
        for part in name.split(separator: "-") {
            if part.allSatisfy(\.isNumber) {
                if part.count < 8 { version.append(part) }   // 20251101 is a date
            } else if family == nil {
                family = String(part)
            }
        }
        return family.map { ($0, version.joined(separator: ".")) }
    }
}

// MARK: Transcripts

/// Counts the replies in Claude Code's transcripts since a start time, local midnight. Each
/// count reads a file only as far as it has grown since the last one, and replies are kept by
/// message id, so the lines Claude Code writes for the parts of one reply, and the copies a
/// resumed session makes, count once.
actor TranscriptCounter {
    private struct Reply {
        var model: String
        var failed: Bool
    }

    private var start: Date?
    private var folders: [URL] = []
    private var offsets: [String: UInt64] = [:]
    private var replies: [String: Reply] = [:]

    /// Most lines are other entries, some of them large: only these are parsed.
    private static let replyMarker = Data(#""type":"assistant""#.utf8)

    func count(in folders: [URL], since start: Date) -> ClaudeCode.Activity {
        if start != self.start || folders != self.folders {
            self.start = start
            self.folders = folders
            offsets = [:]
            replies = [:]
        }
        for folder in folders {
            let projects = folder.appendingPathComponent("projects", isDirectory: true)
            for (file, size) in Self.transcripts(in: projects, changedSince: start) {
                read(file, size: size, since: start)
            }
        }
        var activity = ClaudeCode.Activity()
        for reply in replies.values {
            if reply.failed {
                activity.failed += 1
            } else {
                activity.calls[reply.model, default: 0] += 1
            }
        }
        return activity
    }

    /// The transcripts under `projects` written to since `start`, the sessions' and their
    /// subagents', with their sizes.
    private static func transcripts(in projects: URL, changedSince start: Date) -> [(URL, UInt64)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: projects, includingPropertiesForKeys: Array(keys)) else {
            return []
        }
        var files: [(URL, UInt64)] = []
        for case let file as URL in enumerator where file.pathExtension == "jsonl" {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= start else { continue }
            files.append((file, UInt64(values.fileSize ?? 0)))
        }
        return files
    }

    private func read(_ file: URL, size: UInt64, since start: Date) {
        let path = file.path
        var offset = offsets[path] ?? 0
        if size < offset { offset = 0 }   // rewritten: read it again; nothing counts twice
        guard size > offset, let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return }
        var pending = Data()
        while let chunk = try? handle.read(upToCount: 1 << 22), !chunk.isEmpty {
            pending.append(chunk)
            // Whole lines only: one still being written waits for the next count.
            guard let newline = pending.lastIndex(of: 0x0A) else { continue }
            for line in pending[..<newline].split(separator: 0x0A) {
                scan(line, since: start)
            }
            offset += UInt64(pending.distance(from: pending.startIndex, to: newline) + 1)
            pending = Data(pending[pending.index(after: newline)...])
        }
        offsets[path] = offset
    }

    private func scan(_ line: Data, since start: Date) {
        guard line.range(of: Self.replyMarker) != nil,
              let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              entry["type"] as? String == "assistant",
              let time = JSON.date(entry["timestamp"]), time >= start else { return }
        let message = entry["message"] as? [String: Any] ?? [:]
        if entry["isApiErrorMessage"] as? Bool == true {
            let id = entry["uuid"] as? String ?? message["id"] as? String ?? "\(time.timeIntervalSince1970)"
            replies["failed " + id] = Reply(model: "", failed: true)
        } else if let model = message["model"] as? String, model != "<synthetic>",
                  let id = message["id"] as? String ?? entry["requestId"] as? String ?? entry["uuid"] as? String {
            replies[id] = Reply(model: model, failed: false)
        }
    }
}

// MARK: Store

/// Claude Code's running sessions and today's replies, for the profiles logged in to the
/// organization Headroom shows: the other profiles' usage doesn't count against its limits.
@MainActor
final class ClaudeCodeStore: ObservableObject {
    /// The running sessions, oldest first.
    @Published private(set) var sessions: [ClaudeCode.Session] = []
    /// Today's replies; nil while no profile on this Mac is logged in to the organization.
    @Published private(set) var activity: ClaudeCode.Activity?

    private let home: URL
    private let isRunning: (ClaudeCode.Session) -> Bool
    private let counter = TranscriptCounter()
    private var countTask: Task<Void, Never>?
    /// The profiles' folders as of the last refresh, and whether it came during a count.
    private var folders: [URL] = []
    private var countsAgain = false
    /// The organizations in the profiles' .claude.json files, read again when one changes.
    private var logins: [URL: (modified: Date, organizationID: String?)] = [:]

    /// `home` and `isRunning` stand in for the home folder and the process table in tests.
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         isRunning: @escaping (ClaudeCode.Session) -> Bool = ClaudeCode.isRunning) {
        self.home = home
        self.isRunning = isRunning
    }

    /// The profiles logged in to `organization`.
    func profiles(for organization: String?) -> [ClaudeCode.Profile] {
        guard let organization = organization?.lowercased() else { return [] }
        return ClaudeCode.profiles(home: home, organizationID: cachedOrganizationID)
            .filter { $0.organizationID?.lowercased() == organization }
    }

    /// Reads the sessions again, a few small files, and counts today's replies in the
    /// background. During a count, the next one starts when it ends.
    func refresh(organization: String?) {
        let profiles = profiles(for: organization)
        show(sessions: sessions(in: profiles))
        folders = profiles.map(\.folder)
        guard !folders.isEmpty else {
            activity = nil
            return
        }
        if countTask == nil {
            count()
        } else {
            countsAgain = true
        }
    }

    private func count() {
        let folders = folders
        let midnight = Calendar.current.startOfDay(for: Date())
        countTask = Task { [counter] in
            let counted = await counter.count(in: folders, since: midnight)
            // Profiles that left the organization meanwhile don't count.
            if folders == self.folders, counted != self.activity { self.activity = counted }
            self.countTask = nil
            if self.countsAgain {
                self.countsAgain = false
                if !self.folders.isEmpty { self.count() }
            }
        }
    }

    /// Waits for the counts under way; for tests.
    func finishCounting() async {
        while let countTask {
            await countTask.value
        }
    }

    /// Shows the given numbers, for previews and the README screenshots.
    func show(sessions: [ClaudeCode.Session], activity: ClaudeCode.Activity?) {
        show(sessions: sessions)
        self.activity = activity
    }

    private func show(sessions: [ClaudeCode.Session]) {
        if sessions != self.sessions { self.sessions = sessions }
    }

    private func sessions(in profiles: [ClaudeCode.Profile]) -> [ClaudeCode.Session] {
        profiles
            .flatMap { ClaudeCode.sessions(in: $0.folder, isRunning: isRunning) }
            .sorted { ($0.startedAt ?? .distantPast, $0.id) < ($1.startedAt ?? .distantPast, $1.id) }
    }

    private func cachedOrganizationID(login file: URL) -> String? {
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else {
            return nil
        }
        if let cached = logins[file], cached.modified == modified { return cached.organizationID }
        let organizationID = ClaudeCode.organizationID(login: file)
        logins[file] = (modified, organizationID)
        return organizationID
    }
}
