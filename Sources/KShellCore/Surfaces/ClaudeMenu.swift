import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// A conversation with Claude Code that keeps going.
///
/// One headless `claude` process (`-p` with stream-json in and out) carries
/// the conversation, started on the first message and kept alive while the
/// shell runs, so the menu opening and closing never starts anything new. Its
/// session id is saved, so after a restart the same conversation is resumed
/// (`--resume`) and its history read back from Claude Code's own transcript.
/// ⌃N starts a fresh conversation, on purpose, and ⌃O switches to another
/// one filed with Claude Code — from here or from a terminal.
///
/// Beside the messages, the process takes control requests (the protocol the
/// Agent SDK speaks): stopping a turn without ending the process, the model,
/// the permission mode, usage — and Remote Control, which puts this same
/// conversation on claude.ai/code and the Claude app, so it can be carried on
/// from the phone. What's said there arrives here too.
///
/// Every turn re-reads the whole conversation, so a long one costs more each
/// time. It's kept small: Claude Code compacts it at 200k tokens rather than
/// near the top of a 1M window, it's compacted while idle before the prompt
/// cache runs out (as the terminal does), and one left for hours makes way for
/// a fresh conversation when the menu next opens.
final class ClaudeSession: ObservableObject {
    static let shared = ClaudeSession()

    enum Role { case user, assistant, tool, note }

    struct Entry: Identifiable, Equatable {
        let id: String
        let role: Role
        var text: String
        /// For a tool: what it was given, in a line.
        var detail: String = ""
        var running = false
        var failed = false
        /// Said through Remote Control, not typed here.
        var remote = false
    }

    /// Remote Control: whether it's on, how it's doing, and where to find it.
    struct Remote: Equatable {
        var on = false
        /// off, starting, ready, connected, reconnecting, failed…
        var state = "off"
        var url: String?
        /// The QR code and link card, shown when it comes on.
        var showCard = false
    }

    /// A conversation filed with Claude Code, to switch to.
    struct Past: Identifiable, Equatable {
        let id: String
        /// Its title — the one given it, or the one Claude Code made up, or
        /// failing both, the first thing said.
        var title: String
        /// The last thing said, to tell apart conversations that began alike.
        var last: String
        var modified: Date
    }

    /// Percentages: the context window, and the five-hour and weekly limits.
    struct Usage: Equatable {
        var context: Int?
        /// Tokens in the context, and where it compacts.
        var tokens: Int?
        var compactsAt: Int?
        var fiveHour: Int?
        var week: Int?
    }

    /// What's kept across restarts, beside the session id.
    private struct Saved: Codable {
        var remote = false
        /// The claude.ai session Remote Control was on, to reattach to.
        var bridgeID: String?
        var model: String?
        var mode = "auto"
    }

    static let models = ["opus", "sonnet", "haiku", "fable"]
    /// Where Claude Code compacts: past this, every turn re-reads the lot.
    static let compactWindow = 200_000
    /// Idle this long, the conversation is compacted before the hour-long
    /// prompt cache runs out — or the next message would pay for it all again.
    static let idleCompactAfter: TimeInterval = 54 * 60
    static let idleCompactMin = 60_000
    /// Left this long and this big, a conversation makes way for a fresh one
    /// when the menu opens.
    static let staleAfter: TimeInterval = 6 * 3600
    static let staleMin = 100_000
    /// The modes worth cycling through here. `default` would ask before each
    /// tool, and nothing here can answer.
    static let modes = ["auto", "acceptEdits", "plan"]

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var busy = false
    @Published private(set) var status = "ready"
    @Published private(set) var model: String?
    @Published private(set) var sessionID: String
    @Published private(set) var remote = Remote()
    @Published private(set) var mode: String
    @Published private(set) var usage = Usage()
    /// The conversations to switch to, newest first.
    @Published private(set) var past: [Past] = []

    /// Where the conversation runs, and so which project's sessions it is
    /// filed with.
    let directory = FileManager.default.homeDirectoryForCurrentUser
    private let stateFile: URL
    private let savedFile: URL
    private var saved: Saved
    private var process: Process?
    private var startedAt = Date.distantPast
    private var input: FileHandle?
    private var pending = Data()
    /// The text block being streamed into, by stream index.
    private var streaming: [Int: String] = [:]
    private let parser = DispatchQueue(label: "kshell.claude-session")
    /// Answers awaited for control requests, by request id.
    private var replies: [String: ([String: Any], String?) -> Void] = [:]
    /// Messages sent from here, waiting for the process to echo them back
    /// (anything else it echoes was said through Remote Control).
    private var echoes: [String] = []
    private var stopping = false
    /// The last turn's end, and the idle compaction waiting on it.
    private var lastActive = Date()
    private var idleCompact: DispatchWorkItem?
    private var compacting = false

    private init() {
        let state = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/kshell")
        try? FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        stateFile = state.appendingPathComponent("claude-session")
        savedFile = state.appendingPathComponent("claude.json")
        let id = (try? String(contentsOf: stateFile, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        sessionID = id.flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString.lowercased()
        saved = (try? Data(contentsOf: savedFile)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        mode = saved.mode
        try? sessionID.write(to: stateFile, atomically: true, encoding: .utf8)
        loadHistory()
        // Remote Control was on: bring it back now, not at the next message,
        // so the phone can reach the conversation straight after a restart.
        if saved.remote { DispatchQueue.main.async { self.ensureRunning() } }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: savedFile, options: .atomic) }
    }

    // MARK: talking

    func send(_ text: String) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        entries.append(Entry(id: UUID().uuidString, role: .user, text: message))
        idleCompact?.cancel()
        ensureRunning()
        guard write(["type": "user", "message": ["role": "user", "content": message]]) else {
            note("Couldn't reach Claude Code.")
            return
        }
        echoes.append(message)
        busy = true
        status = "thinking…"
    }

    /// Stop the turn in progress. The process stays, and so does Remote
    /// Control; only if it doesn't stop does the process go (the conversation
    /// doesn't — the next message resumes it).
    func interrupt() {
        guard busy else { return }
        stopping = true
        status = "stopping…"
        let process = self.process
        request(["subtype": "interrupt"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.busy, self.stopping, self.process === process else { return }
            process?.terminate()
        }
    }

    /// Put this conversation away and start a new one. Remote Control, if
    /// it's on, comes back on for the new one.
    func startOver() {
        open(UUID().uuidString.lowercased())
    }

    /// Put this conversation away and carry on another. A turn in progress
    /// stops; Remote Control, if it's on, moves to the other conversation.
    func switchTo(_ id: String) {
        guard id != sessionID else { return }
        open(id)
        loadHistory()
    }

    private func open(_ id: String) {
        process?.terminate()
        process = nil
        input = nil
        sessionID = id
        try? sessionID.write(to: stateFile, atomically: true, encoding: .utf8)
        saved.bridgeID = nil
        save()
        remote.url = nil
        entries = []
        streaming = [:]
        usage = Usage()
        finishTurn()
        idleCompact?.cancel()
        if saved.remote { ensureRunning() }
    }

    /// The title of the conversation on now, once it has one.
    var title: String? { past.first { $0.id == sessionID }?.title }

    /// Opening the menu on a conversation left for hours, and big: start a
    /// fresh one rather than pay to re-read it all. It's still under ⌃O.
    func freshenIfStale() {
        guard !busy else { return }
        let file = transcript, id = sessionID, running = process?.isRunning == true
        let idle = running ? lastActive : (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let idle, Date().timeIntervalSince(idle) > Self.staleAfter else { return }
        let known = usage.tokens
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let size = known ?? Self.contextSize(in: file), size >= Self.staleMin else { return }
            DispatchQueue.main.async {
                guard let self, self.sessionID == id, !self.busy else { return }
                let hours = Int(Date().timeIntervalSince(idle) / 3600)
                self.startOver()
                self.note("New conversation — the last one sat \(hours)h at \(size / 1000)k tokens, and picking it up would re-read it all. ⌃O to go back to it.")
            }
        }
    }

    /// How big the conversation was at its last turn, from the transcript:
    /// what that turn's request carried. Unknown once it's been compacted since.
    private static func contextSize(in file: URL) -> Int? {
        for line in lines(of: file, from: .end, bytes: 1 << 20).reversed() {
            if line.contains(#""compact_boundary""#) { return nil }
            guard line.contains(#""type":"assistant""#), line.contains(#""usage""#),
                  let event = json(line), event["isSidechain"] as? Bool != true,
                  let usage = (event["message"] as? [String: Any])?["usage"] as? [String: Any] else { continue }
            return ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
                .reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
        }
        return nil
    }

    /// After a turn: if nothing more is said for a while, compact before the
    /// cache runs out.
    private func scheduleIdleCompact() {
        idleCompact?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.compactIfIdle() }
        idleCompact = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleCompactAfter, execute: work)
    }

    private func compactIfIdle() {
        guard process?.isRunning == true, !busy else { return }
        request(["subtype": "get_context_usage", "detail": "summary"]) { [weak self] response, _ in
            guard let self, !self.busy, self.process?.isRunning == true,
                  let tokens = response["totalTokens"] as? Int, tokens >= Self.idleCompactMin else { return }
            guard self.write(["type": "user", "message": ["role": "user", "content": "/compact"]]) else { return }
            self.echoes.append("/compact")
            self.compacting = true
            self.busy = true
            self.status = "compacting…"
        }
    }

    /// Look again at the conversations Claude Code has filed for this
    /// directory. Only the ends of each are read: a long one runs to hundreds
    /// of megabytes.
    func refreshPast() {
        let folder = transcript.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let found = files.filter { $0.pathExtension == "jsonl" }
                .compactMap(Self.describe)
                .sorted { $0.modified > $1.modified }
            DispatchQueue.main.async { self?.past = found }
        }
    }

    private static func describe(_ file: URL) -> Past? {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        var named: String?, made: String?, first: String?, last: String?
        for line in Self.lines(of: file, from: .start, bytes: 256 << 10) where first == nil {
            guard line.contains(#""type":"user""#), let event = Self.json(line), event["isMeta"] as? Bool != true,
                  event["isSidechain"] as? Bool != true else { continue }
            first = Self.said(event["message"])
        }
        for line in Self.lines(of: file, from: .end, bytes: 1 << 20) {
            if line.contains(#""type":"custom-title""#) {
                named = Self.json(line)?["customTitle"] as? String ?? named
            } else if line.contains(#""type":"ai-title""#) {
                made = Self.json(line)?["aiTitle"] as? String ?? made
            } else if line.contains(#""type":"last-prompt""#) {
                last = Self.json(line)?["lastPrompt"] as? String ?? last
            }
        }
        // nothing was ever said in it
        guard let title = named ?? made ?? first ?? last else { return nil }
        return Past(id: file.deletingPathExtension().lastPathComponent,
                    title: Self.oneLine(title, 90), last: Self.oneLine(last ?? "", 120), modified: modified)
    }

    /// What a user message said, if it said anything in words.
    private static func said(_ message: Any?) -> String? {
        let content = (message as? [String: Any])?["content"]
        let text = (content as? String) ?? (content as? [[String: Any]])?
            .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            .first
        guard let text, !text.hasPrefix("<"), !text.isEmpty else { return nil }
        return text
    }

    private static func oneLine(_ text: String, _ limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }

    private static func json(_ line: Substring) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
    }

    private enum End { case start, end }

    /// The whole lines in the first or last `bytes` of a file.
    private static func lines(of file: URL, from end: End, bytes: Int) -> [Substring] {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let offset = end == .end && size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.read(upToCount: bytes) else { return [] }
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
        // a line cut through by where the read began or stopped
        if offset > 0, !lines.isEmpty { lines.removeFirst() }
        if UInt64(data.count) + offset < size, !lines.isEmpty { lines.removeLast() }
        return lines
    }

    // MARK: remote control, model, mode, usage

    func toggleRemote() {
        saved.remote.toggle()
        save()
        if saved.remote {
            ensureRunning()   // turns it on once the process is up
        } else {
            if process?.isRunning == true { request(["subtype": "remote_control", "enabled": false]) }
            saved.bridgeID = nil
            save()
            remote = Remote()
        }
    }

    func toggleRemoteCard() { remote.showCard.toggle() }

    private func enableRemote(reattach: Bool = true) {
        remote.on = true
        remote.state = "starting"
        var body: [String: Any] = ["subtype": "remote_control", "enabled": true, "name": "kshell",
                                   // the claude.ai session outlives the process, so a
                                   // restart can come back to it
                                   "keep_session_on_exit": true]
        if reattach, let id = saved.bridgeID { body["reattach_session_id"] = id }
        request(body) { [weak self] response, error in
            guard let self, self.saved.remote else { return }
            if let error {
                // The old session may be gone: start a new one, once.
                if reattach, self.saved.bridgeID != nil {
                    self.saved.bridgeID = nil
                    self.save()
                    self.enableRemote(reattach: false)
                    return
                }
                self.remote.state = "failed"
                self.note("Remote Control didn't start: \(error)")
                return
            }
            let firstTime = self.remote.url == nil
            self.remote.url = response["session_url"] as? String
            if let id = response["bridge_session_id"] as? String, id != self.saved.bridgeID {
                self.saved.bridgeID = id
                self.save()
            }
            if self.remote.state == "starting" { self.remote.state = "ready" }
            if firstTime { self.remote.showCard = true }
        }
    }

    /// The next model along.
    func cycleModel() {
        let current = Self.models.firstIndex { model?.contains($0) == true } ?? -1
        let next = Self.models[(current + 1) % Self.models.count]
        request(["subtype": "set_model", "model": next]) { [weak self] response, error in
            guard let self else { return }
            if let error { return self.note("Couldn't switch to \(next): \(error)") }
            self.model = response["model"] as? String ?? next
            self.saved.model = next
            self.save()
            self.refreshUsage()
        }
    }

    /// The next permission mode along.
    func cycleMode() {
        let next = Self.modes[((Self.modes.firstIndex(of: mode) ?? -1) + 1) % Self.modes.count]
        request(["subtype": "set_permission_mode", "mode": next]) { [weak self] response, error in
            guard let self else { return }
            if let error { return self.note("Couldn't switch to \(next): \(error)") }
            self.mode = response["mode"] as? String ?? next
            self.saved.mode = self.mode
            self.save()
        }
    }

    /// How full the context is and how much of the limits is used. Only asks
    /// a process that's already running; it doesn't start one for this.
    func refreshUsage() {
        guard process?.isRunning == true else { return }
        // the summary is worked out locally; the full breakdown counts each
        // part with the API
        request(["subtype": "get_context_usage", "detail": "summary"]) { [weak self] response, _ in
            if let percent = response["percentage"] as? Int { self?.usage.context = percent }
            if let tokens = response["totalTokens"] as? Int { self?.usage.tokens = tokens }
            if let at = response["autoCompactThreshold"] as? Int { self?.usage.compactsAt = at }
        }
        request(["subtype": "get_usage"]) { [weak self] response, _ in
            let limits = response["rate_limits"] as? [String: Any]
            func used(_ key: String) -> Int? {
                ((limits?[key] as? [String: Any])?["utilization"] as? NSNumber)?.intValue
            }
            self?.usage.fiveHour = used("five_hour")
            self?.usage.week = used("seven_day")
        }
    }

    // MARK: the protocol

    @discardableResult
    private func write(_ object: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: object), let input else { return false }
        input.write(data + Data("\n".utf8))
        return true
    }

    /// A control request; `reply` gets the answer, or the error.
    private func request(_ body: [String: Any], reply: (([String: Any], String?) -> Void)? = nil) {
        ensureRunning()
        let id = UUID().uuidString
        if let reply { replies[id] = reply }
        if !write(["type": "control_request", "request_id": id, "request": body]) {
            replies[id] = nil
            reply?([:], "Claude Code isn't running")
        }
    }

    private func answered(_ response: [String: Any]) {
        guard let id = response["request_id"] as? String, let reply = replies.removeValue(forKey: id) else { return }
        let error = response["subtype"] as? String == "error" ? (response["error"] as? String ?? "failed") : nil
        reply(response["response"] as? [String: Any] ?? [:], error)
    }

    func stop() {
        process?.terminate()
        process = nil
        input = nil
    }

    /// Whatever was waiting on the process won't get an answer now.
    private func dropReplies() {
        let waiting = replies.values
        replies = [:]
        echoes = []
        for reply in waiting { reply([:], "Claude Code stopped") }
    }

    // MARK: the process

    private var transcript: URL {
        // Claude Code files a session under its directory, with every
        // character that isn't a letter or a digit turned into a dash
        let key = String(directory.path.map { $0.isLetter || $0.isNumber ? $0 : "-" })
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects/\(key)/\(sessionID).jsonl")
    }

    private func ensureRunning() {
        if let process, process.isRunning { return }
        let resume = FileManager.default.fileExists(atPath: transcript.path)
        var flags = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json",
            // echo what's said back, so what comes through Remote Control shows
            "--include-partial-messages", "--replay-user-messages", "--verbose", "--permission-mode", mode,
            resume ? "--resume" : "--session-id", sessionID,
        ]
        if let model = saved.model { flags += ["--model", model] }
        // compact at a size that's cheap to carry, not near the top of the window
        let command = "CLAUDE_CODE_AUTO_COMPACT_WINDOW=\(Self.compactWindow) claude " + flags.map(Shell.quote).joined(separator: " ")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // a login shell, for the PATH and environment a terminal would have
        process.arguments = ["-lc", "exec env \(command)"]
        process.currentDirectoryURL = directory
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle(forWritingAtPath: "/dev/null")
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.parser.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard let self, self.process === ended else { return }
                self.process = nil
                self.input = nil
                self.dropReplies()
                if self.busy {
                    self.finishTurn()
                    self.note(self.stopping ? "Stopped." : "Claude Code stopped. The next message picks the conversation up again.")
                }
                self.stopping = false
                if self.saved.remote {
                    self.remote.state = "off"
                    // Keep the phone's way in open — unless it's dying as it
                    // starts, which would only go round and round.
                    if Date().timeIntervalSince(self.startedAt) > 15 {
                        self.ensureRunning()
                    } else {
                        self.remote.state = "failed"
                        self.note("Remote Control is off: Claude Code keeps stopping. ⌃R to try again.")
                        self.saved.remote = false
                        self.save()
                    }
                }
            }
        }
        do {
            try process.run()
        } catch {
            note("Couldn't start claude: \(error.localizedDescription)")
            return
        }
        self.process = process
        startedAt = Date()
        input = stdin.fileHandleForWriting
        if !busy { status = "starting…" }
        if saved.remote { enableRemote() }
    }

    /// Whole lines out of the stream, as they arrive.
    private func consume(_ data: Data) {
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending.subdata(in: pending.startIndex..<newline)
            pending.removeSubrange(pending.startIndex...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            DispatchQueue.main.async { [weak self] in self?.handle(object) }
        }
    }

    private func handle(_ event: [String: Any]) {
        // what a subagent says stays inside its tool call
        if event["parent_tool_use_id"] is String { return }
        switch event["type"] as? String {
        case "control_response":
            if let response = event["response"] as? [String: Any] { answered(response) }
        case "control_request":
            // Nothing is asked of a host here; say so, rather than leave it waiting.
            if let id = event["request_id"] as? String {
                write(["type": "control_response",
                       "response": ["subtype": "error", "request_id": id, "error": "not supported by kshell"]])
            }
        case "system":
            switch event["subtype"] as? String {
            case "init":
                model = event["model"] as? String
                if let mode = event["permissionMode"] as? String { self.mode = mode }
                if let id = event["session_id"] as? String, id != sessionID {
                    sessionID = id
                    try? id.write(to: stateFile, atomically: true, encoding: .utf8)
                }
                if busy { status = "thinking…" } else if status == "starting…" { status = "ready" }
            case "status":
                if let mode = event["permissionMode"] as? String { self.mode = mode }
                if event["status"] as? String == "compacting" { status = "compacting…" }
            case "compact_boundary":
                let meta = event["compact_metadata"] as? [String: Any] ?? event["compactMetadata"] as? [String: Any]
                let before = (meta?["pre_tokens"] ?? meta?["preTokens"]) as? Int
                let why = compacting ? "while idle, before the cache ran out" : "to keep each turn cheap"
                note("Compacted \(why)" + (before.map { " — \($0 / 1000)k tokens summarized." } ?? "."))
            case "bridge_state":
                if saved.remote, let state = event["state"] as? String { remote.state = state }
            default:
                break
            }
        case "stream_event":
            guard let inner = event["event"] as? [String: Any] else { return }
            // A turn begun from the phone: busy here too.
            if !busy {
                busy = true
                status = "thinking…"
            }
            let index = inner["index"] as? Int ?? 0
            switch inner["type"] as? String {
            case "content_block_start":
                let block = inner["content_block"] as? [String: Any]
                if block?["type"] as? String == "text" {
                    let id = UUID().uuidString
                    streaming[index] = id
                    entries.append(Entry(id: id, role: .assistant, text: ""))
                    status = "writing…"
                } else if block?["type"] as? String == "tool_use", let id = block?["id"] as? String {
                    let name = block?["name"] as? String ?? "tool"
                    entries.append(Entry(id: id, role: .tool, text: name, running: true))
                    status = "using \(name)…"
                }
            case "content_block_delta":
                let delta = inner["delta"] as? [String: Any]
                guard delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String,
                      let id = streaming[index], let at = entries.lastIndex(where: { $0.id == id }) else { return }
                entries[at].text += text
            case "message_stop":
                streaming = [:]
            default:
                break
            }
        case "assistant":
            // the whole message: the tools' inputs are complete now
            let content = (event["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            for block in content where block["type"] as? String == "tool_use" {
                guard let id = block["id"] as? String, let at = entries.lastIndex(where: { $0.id == id }) else { continue }
                entries[at].detail = Self.summary(of: block["input"] as? [String: Any] ?? [:])
            }
        case "user":
            let raw = (event["message"] as? [String: Any])?["content"]
            // What was said: typed here (an echo — already shown), or
            // through Remote Control (new here).
            let said = (raw as? String) ?? (raw as? [[String: Any]])?
                .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                .joined(separator: "\n")
            if let said, !said.isEmpty, !said.hasPrefix("<") {
                if let at = echoes.firstIndex(of: said.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    echoes.remove(at: at)
                } else {
                    entries.append(Entry(id: event["uuid"] as? String ?? UUID().uuidString, role: .user,
                                         text: said, remote: true))
                    busy = true
                    status = "thinking…"
                }
            }
            let content = raw as? [[String: Any]] ?? []
            for block in content where block["type"] as? String == "tool_result" {
                guard let id = block["tool_use_id"] as? String, let at = entries.lastIndex(where: { $0.id == id }) else { continue }
                entries[at].running = false
                entries[at].failed = block["is_error"] as? Bool ?? false
                status = "thinking…"
            }
        case "result":
            if compacting {
                // the idle compaction's own result: nothing more to say
            } else if stopping {
                note("Stopped.")
            } else if event["is_error"] as? Bool == true, let message = event["result"] as? String, !message.isEmpty {
                note(message)
            }
            finishTurn()
            refreshUsage()
        default:
            break
        }
    }

    private func finishTurn() {
        if process?.isRunning == true { scheduleIdleCompact() }
        lastActive = Date()
        busy = false
        stopping = false
        compacting = false
        status = "ready"
        streaming = [:]
        for index in entries.indices where entries[index].running { entries[index].running = false }
    }

    private func note(_ text: String) {
        entries.append(Entry(id: UUID().uuidString, role: .note, text: text))
    }

    /// A tool's input in a line: the command, the file, the pattern.
    static func summary(of input: [String: Any]) -> String {
        for key in ["command", "file_path", "pattern", "url", "query", "description", "prompt", "path"] {
            if let value = input[key] as? String, !value.isEmpty {
                let line = value.split(separator: "\n").first.map(String.init) ?? value
                return line.count > 140 ? String(line.prefix(140)) + "…" : line
            }
        }
        return ""
    }

    // MARK: history

    /// The conversation so far, read back from Claude Code's transcript: what
    /// was said, and which tools ran.
    private func loadHistory() {
        let file = transcript, id = sessionID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let restored = Self.history(in: file)
            DispatchQueue.main.async {
                // still the same conversation, and nothing said in it meanwhile
                guard let self, self.sessionID == id, self.entries.isEmpty else { return }
                self.entries = restored
            }
        }
    }

    /// The last of a transcript, read back: only its end, enough for the 80
    /// entries kept.
    private static func history(in file: URL) -> [Entry] {
        var restored: [Entry] = []
        for line in lines(of: file, from: .end, bytes: 8 << 20) {
            guard let data = line.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  event["isSidechain"] as? Bool != true, event["isMeta"] as? Bool != true,
                  let message = event["message"] as? [String: Any] else { continue }
            let uuid = event["uuid"] as? String ?? UUID().uuidString
            switch event["type"] as? String {
            case "user":
                if let said = message["content"] as? String, !said.hasPrefix("<") {
                    restored.append(Entry(id: uuid, role: .user, text: said))
                } else if let blocks = message["content"] as? [[String: Any]] {
                    for block in blocks {
                        if block["type"] as? String == "text", let said = block["text"] as? String, !said.hasPrefix("<") {
                            restored.append(Entry(id: uuid + "-t", role: .user, text: said))
                        } else if block["type"] as? String == "tool_result", let id = block["tool_use_id"] as? String,
                                  let at = restored.lastIndex(where: { $0.id == id }) {
                            restored[at].failed = block["is_error"] as? Bool ?? false
                        }
                    }
                }
            case "assistant":
                for (index, block) in (message["content"] as? [[String: Any]] ?? []).enumerated() {
                    if block["type"] as? String == "text", let said = block["text"] as? String, !said.isEmpty {
                        restored.append(Entry(id: "\(uuid)-\(index)", role: .assistant, text: said))
                    } else if block["type"] as? String == "tool_use", let id = block["id"] as? String {
                        restored.append(Entry(id: id, role: .tool, text: block["name"] as? String ?? "tool",
                                              detail: Self.summary(of: block["input"] as? [String: Any] ?? [:])))
                    }
                }
            default:
                break
            }
        }
        return Array(restored.suffix(80))
    }
}

// MARK: - the menu

/// The Claude menu: the conversation, and a line to say the next thing.
final class ClaudeMenu {
    private let overlay: OverlayLauncher

    init(viewModel: BarViewModel) {
        overlay = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: MenuSize.large,
            content: { onClose in
                AnyView(ClaudeMenuView(viewModel: viewModel, session: .shared, onClose: onClose))
            }
        )
        // Up front, not when first opened: with Remote Control on, the
        // conversation must be reachable from the phone from the start.
        let session = ClaudeSession.shared
        overlay.onShow = {
            session.freshenIfStale()
            session.refreshUsage()
            session.refreshPast()
        }
    }

    func toggle() { overlay.toggle() }
    func show() { overlay.show() }
    func hide(animated: Bool = true) { overlay.hide(animated: animated) }
}

struct ClaudeMenuView: View {
    @ObservedObject var viewModel: BarViewModel
    @ObservedObject var session: ClaudeSession
    let onClose: () -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool
    /// The list of conversations is up in place of this one.
    @State private var picking = false
    /// What the list is narrowed to, typed where a message would be.
    @State private var query = ""
    @State private var chosen = 0
    @State private var hovered: String?
    @Namespace private var highlight

    private var bar: BarConfig { viewModel.appearance }
    private var palette: KitPalette { KitPalette(theme: viewModel.theme, bar: bar) }

    var body: some View {
        VStack(spacing: 0) {
            KitHeader(icon: "sparkle", title: "Claude", subtitle: subtitle, palette: palette) {
                HStack(spacing: 8) {
                    if session.busy { KitSpinner(palette: palette) }
                    Button(action: togglePicking) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(picking ? palette.accent : palette.dim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill((picking ? palette.accent : palette.dim).opacity(picking ? 0.14 : 0.06)))
                    }
                    .pressBounce()
                    .help("Conversations — switch to another (⌃O)")
                    RemotePill(remote: session.remote, palette: palette) {
                        session.remote.on ? session.toggleRemoteCard() : session.toggleRemote()
                    }
                }
                .animation(.kBouncy, value: session.busy)
            }
            if session.remote.on, session.remote.showCard, let url = session.remote.url {
                RemoteCard(url: url, state: session.remote.state, palette: palette, font: bar.fontFamily,
                           onHide: session.toggleRemoteCard, onStop: session.toggleRemote)
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            // the list of conversations slides in over this one from the side
            // it's filed on, and back out to it
            ZStack {
                if picking {
                    conversations.transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    transcript.transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .clipped()
            composer
            KitFooter(hints: picking
                        ? [("↑↓", "choose"), ("⏎", "open"), ("⌃N", "new chat"), ("esc", "back")]
                        : [("⏎", "send"), ("⌃C", "stop"), ("⌃N", "new chat"), ("⌃O", "chats"), ("⌃R", "remote"),
                           ("⌃S", "model"), ("⌃X", "mode"), ("esc", "close")],
                      palette: palette) {
                HStack(spacing: 6) {
                    Button(action: session.cycleMode) {
                        Meter(label: Self.modeName(session.mode), value: nil, palette: palette)
                    }
                    .buttonStyle(.plain)
                    .help("Permission mode — ⌃X for the next")
                    if let context = session.usage.context {
                        Meter(label: "ctx", value: context, palette: palette).help(contextHelp)
                    }
                    if let hours = session.usage.fiveHour {
                        Meter(label: "5h", value: hours, palette: palette).help("Five-hour limit used")
                    }
                    if let week = session.usage.week {
                        Meter(label: "7d", value: week, palette: palette).help("Weekly limit used")
                    }
                    Text(session.title ?? String(session.sessionID.prefix(8)))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(palette.dim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 180, alignment: .leading)
                        .help(session.sessionID)
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.remote)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(PanelSurface(viewModel: viewModel, edge: .top, fallback: SheetShape(radius: 22)))
        .onKeyPress(.escape) { back(); return .handled }
        .onKeyPress(keys: ["c"]) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            session.interrupt()
            return .handled
        }
        .onKeyPress(keys: ["n"]) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            withAnimation(.kLayout) {
                session.startOver()
                picking = false
            }
            return .handled
        }
        .onKeyPress(keys: ["o"]) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            togglePicking()
            return .handled
        }
        .onKeyPress(keys: ["r", "s", "x"]) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            switch press.characters {
            case "r": session.toggleRemote()
            case "s": session.cycleModel()
            default: session.cycleMode()
            }
            return .handled
        }
        .onExitCommand { back() }
        .onAppear { refocus() }
        .onPanelKey { refocus() }
    }

    private var contextHelp: String {
        guard let tokens = session.usage.tokens else { return "Context window used" }
        let at = session.usage.compactsAt.map { ", compacts at \($0 / 1000)k" } ?? ""
        return "Context: \(tokens / 1000)k tokens\(at)"
    }

    private var subtitle: String {
        let model = session.model.map { $0.replacingOccurrences(of: "claude-", with: "") }
        return [session.status, model].compactMap { $0 }.joined(separator: " · ")
    }

    /// Esc: out of the list of conversations, or else away.
    private func back() {
        if picking { withAnimation(.kLayout) { picking = false } } else { onClose() }
    }

    private func togglePicking() {
        withAnimation(.kLayout) { picking.toggle() }
        if picking {
            query = ""
            chosen = 0
            session.refreshPast()
        }
        refocus()
    }

    static func modeName(_ mode: String) -> String {
        switch mode {
        case "acceptEdits": return "edits ok"
        case "bypassPermissions": return "bypass"
        default: return mode
        }
    }

    // MARK: the conversation

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if session.entries.isEmpty {
                        KitEmpty(icon: "sparkle", title: "Ask me anything",
                                 detail: "One conversation that keeps going — close this and come back, it's still here.",
                                 palette: palette)
                            .frame(height: 300)
                    }
                    ForEach(session.entries) { entry in
                        row(entry)
                            .id(entry.id)
                            .transition(.asymmetric(
                                insertion: .offset(y: 14).combined(with: .opacity)
                                    .combined(with: .scale(scale: 0.97, anchor: entry.role == .user ? .bottomTrailing : .bottomLeading)),
                                removal: .opacity
                            ))
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .animation(.kLayout, value: session.entries.map(\.id))
            }
            .onChange(of: session.entries) { old, new in
                // Something new said: glide down to it. More of what's being
                // written comes many times a second, and just keeps up.
                if old.count != new.count, !old.isEmpty {
                    withAnimation(.kLayout) { proxy.scrollTo("end", anchor: .bottom) }
                } else {
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    @ViewBuilder
    private func row(_ entry: ClaudeSession.Entry) -> some View {
        switch entry.role {
        case .user:
            HStack(alignment: .bottom, spacing: 6) {
                Spacer(minLength: 80)
                if entry.remote {
                    Image(systemName: "iphone")
                        .font(.system(size: 10))
                        .foregroundColor(palette.dim)
                        .help("Sent through Remote Control")
                }
                Text(entry.text)
                    .font(.custom(bar.fontFamily, size: 13))
                    .foregroundColor(palette.foreground)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.accent.opacity(0.18)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(palette.accent.opacity(0.4), lineWidth: 1))
            }
        case .assistant:
            MarkdownView(text: entry.text, palette: palette, font: bar.fontFamily)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .tool:
            HStack(spacing: 8) {
                ZStack {
                    if entry.running {
                        KitSpinner(palette: palette, size: 10)
                    } else {
                        Image(systemName: entry.failed ? "xmark.circle" : "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundColor(entry.failed ? .red.opacity(0.8) : palette.accent.opacity(0.8))
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    }
                }
                .frame(width: 12, height: 12)
                .animation(.kBouncy, value: entry.running)
                Text(entry.text)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.highlight)
                Text(entry.detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(palette.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(palette.foreground.opacity(0.05)))
        case .note:
            Text(entry.text)
                .font(.custom(bar.fontFamily, size: 11).italic())
                .foregroundColor(palette.dim)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: the other conversations

    private var matches: [ClaudeSession.Past] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return session.past }
        return session.past.filter { past in
            let haystack = (past.title + " " + past.last).lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    private var conversations: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if matches.isEmpty {
                        KitEmpty(icon: "bubble.left.and.bubble.right",
                                 title: session.past.isEmpty ? "No conversations yet" : "Nothing matches",
                                 detail: session.past.isEmpty ? "What you say here is kept, and shows up in this list."
                                                              : "Try fewer words.",
                                 palette: palette)
                            .frame(height: 300)
                    }
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, past in
                        conversation(past, selected: index == chosen)
                            .id(past.id)
                            .onTapGesture { open(past) }
                            .onHover { hovered = $0 ? past.id : (hovered == past.id ? nil : hovered) }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .onChange(of: chosen) { _, index in
                guard matches.indices.contains(index) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(matches[index].id) }
            }
        }
        .onChange(of: query) { _, _ in withAnimation(.kSelect) { chosen = 0 } }
    }

    private func conversation(_ past: ClaudeSession.Past, selected: Bool) -> some View {
        let current = past.id == session.sessionID
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: current ? "sparkle" : "bubble.left")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(current ? palette.accent : palette.dim)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(past.title)
                    .font(.custom(bar.fontFamily, size: 13).weight(.medium))
                    .foregroundColor(palette.foreground)
                    .lineLimit(1)
                if !past.last.isEmpty, past.last != past.title {
                    Text(past.last)
                        .font(.custom(bar.fontFamily, size: 11))
                        .foregroundColor(palette.dim)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Self.when(past.modified))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(palette.dim)
                if current {
                    Text("open")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(palette.accent)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .kitCard(selected: selected, hovered: hovered == past.id, palette: palette, highlight: highlight, radius: 12)
    }

    private static func when(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "just now"
            : RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }

    private func open(_ past: ClaudeSession.Past) {
        withAnimation(.kLayout) {
            session.switchTo(past.id)
            picking = false
        }
        refocus()
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard picking, !matches.isEmpty else { return .ignored }
        withAnimation(.kSelect) { chosen = min(max(chosen + step, 0), matches.count - 1) }
        return .handled
    }

    // MARK: the composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(picking ? "Find a conversation…" : session.busy ? "Claude is working — ⌃C to stop" : "Ask Claude…",
                      text: picking ? $query : $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.custom(bar.fontFamily, size: 13.5))
                .foregroundColor(palette.foreground)
                .lineLimit(1...8)
                .focused($focused)
                .onKeyPress(.return, phases: .down) { press in
                    if picking {
                        if matches.indices.contains(chosen) { open(matches[chosen]) }
                        return .handled
                    }
                    if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                    submit()
                    return .handled
                }
                .onKeyPress(.upArrow, phases: .held) { _ in move(-1) }
                .onKeyPress(.downArrow, phases: .held) { _ in move(1) }
            Button(action: submit) {
                Image(systemName: picking ? "magnifyingglass" : "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.black.opacity(0.8))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(armed ? palette.accent : palette.dim.opacity(0.5)))
                    .shadow(color: palette.accent.opacity(armed ? 0.6 : 0), radius: 7)
                    .scaleEffect(armed ? 1 : 0.92)
            }
            .pressBounce()
            .animation(.kBouncy, value: armed)
            .animation(.kSelect, value: picking)
            .disabled(picking || draft.isEmpty || session.busy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.foreground.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(palette.accent.opacity(focused ? 0.6 : 0.2), lineWidth: 1))
        .animation(.kHover, value: focused)
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    /// There's something to send, and nothing in its way.
    private var armed: Bool { !draft.isEmpty && !session.busy }

    private func submit() {
        guard !picking, !session.busy else { return }
        let text = draft
        draft = ""
        session.send(text)
    }

    private func refocus() {
        DispatchQueue.main.async { focused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}

/// Remote Control in the header: off, or how it's doing. Click it to turn it
/// on, or once on, to show the code for the phone.
private struct RemotePill: View {
    let remote: ClaudeSession.Remote
    let palette: KitPalette
    let action: () -> Void

    private var colour: Color {
        switch remote.state {
        case "connected": return palette.accent
        case "ready": return palette.highlight
        case "failed": return .red.opacity(0.85)
        case "off": return palette.dim
        default: return .orange.opacity(0.9)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: remote.on ? "iphone.radiowaves.left.and.right" : "iphone")
                    .font(.system(size: 10, weight: .semibold))
                Text(remote.on ? remote.state : "remote")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            }
            .foregroundColor(colour)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(colour.opacity(remote.on ? 0.14 : 0.06)))
            .overlay(Capsule().stroke(colour.opacity(remote.on ? 0.5 : 0.2), lineWidth: 1))
            .contentTransition(.numericText())
        }
        .pressBounce()
        .help(remote.on ? "Remote Control — click for the link, ⌃R to turn it off"
                        : "Remote Control — carry this conversation on from your phone (⌃R)")
    }
}

/// The way in from the phone: a QR code to scan, and the link.
private struct RemoteCard: View {
    let url: String
    let state: String
    let palette: KitPalette
    let font: String
    let onHide: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            if let code = Self.qr(url) {
                Image(nsImage: code)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 92, height: 92)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Remote Control is on")
                    .font(.custom(font, size: 14).weight(.semibold))
                    .foregroundColor(palette.foreground)
                Text("Scan with your phone, or open the link in the Claude app or on claude.ai — it's this same conversation, and what's said there shows up here.")
                    .font(.custom(font, size: 11))
                    .foregroundColor(palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Text(url)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.highlight)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    action("Copy link", "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url, forType: .string)
                    }
                    action("Open", "safari") {
                        if let link = URL(string: url) { NSWorkspace.shared.open(link) }
                    }
                    action("Hide", "chevron.up", onHide)
                    action("Turn off", "power", onStop)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.accent.opacity(0.35), lineWidth: 1))
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(palette.foreground)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(palette.foreground.opacity(0.08)))
        }
        .pressBounce()
    }

    /// A crisp QR code for the link.
    static func qr(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}

/// A small reading in the footer: a label, and a percentage when there is one,
/// warming as it fills.
private struct Meter: View {
    let label: String
    let value: Int?
    let palette: KitPalette

    private var colour: Color {
        guard let value else { return palette.highlight }
        return value >= 90 ? .red.opacity(0.85) : value >= 70 ? .orange.opacity(0.9) : palette.dim
    }

    var body: some View {
        HStack(spacing: 3) {
            Text(label).rolls(label)
            if let value { Text("\(value)%").fontWeight(.semibold).rolls(value) }
        }
        .font(.system(size: 9.5, design: .monospaced))
        .foregroundColor(colour)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(colour.opacity(0.1)))
    }
}
