import AppKit
import Combine

/// Clips, the way game clippers do them: the last half minute of the screen
/// is always kept, and "jarvis, clip that" (or `kshell clip`) saves it.
///
/// `[clips]` in the config turns it on; the bar's `clips` widget (or
/// `clips_toggle`) pauses and resumes it, and a pause is remembered across
/// restarts, as keep-awake is.
public final class Clips: ObservableObject {
    public static let shared = Clips()

    /// The screen is being kept.
    @Published public private(set) var recording = false
    /// The phrase is being listened for.
    @Published public private(set) var listening = false
    /// A clip was just saved: the widget flashes.
    @Published public private(set) var justSaved = false
    /// What's wrong, when something is.
    @Published public private(set) var problem: String?

    /// A clip was saved (where, how long, from which app) or failed.
    public var onSaved: ((URL, Double, String) -> Void)?
    public var onFailed: ((String) -> Void)?

    private(set) var config = ClipsConfig()
    private let buffer = ClipBuffer(seconds: 30)
    private lazy var recorder: ClipRecorder = {
        let recorder = ClipRecorder(buffer: buffer)
        recorder.onStopped = { [weak self] error in self?.streamStopped(error) }
        return recorder
    }()
    private var voice: ClipVoice?
    private var starting = false
    private var saving = false
    private var lastSave = Date.distantPast
    private var retry: DispatchWorkItem?
    /// Apps opening and quitting, for `mic_apps`.
    private var appWatch: [NSObjectProtocol] = []
    /// The listening problem a card has already been shown for.
    private var toldProblem: String?
    private let writeQueue = DispatchQueue(label: "kshell.clips.write", qos: .userInitiated)

    /// Where a pause is remembered.
    static var pausedFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/kshell/clips-paused")
    }

    public var paused: Bool { FileManager.default.fileExists(atPath: Self.pausedFile.path) }

    /// Follow the config: start, stop, or start again with new settings.
    public func apply(_ config: ClipsConfig) {
        let old = self.config
        self.config = config
        buffer.seconds = config.seconds
        voice?.phrase = ClipPhrase(config.phrase)
        buffer.micVolume = Float(config.micVolume)
        guard config.enabled, !paused else {
            stopAll()
            return
        }
        watchApps()
        if recording, old.recorderSettings != config.recorderSettings {
            recorder.stop()
            recording = false
        }
        if !recording { startRecording() }
        if voice != nil, old.language != config.language || !config.voice {
            voice?.stop()
            voice = nil
            listening = false
        }
        if config.voice, voice == nil { startVoice() }
        if recording { followMic() }
    }

    public func toggle() { setOn(!(config.enabled && !paused)) }

    /// Resume (or pause) it; remembered.
    public func setOn(_ on: Bool) {
        let file = Self.pausedFile
        if on {
            try? FileManager.default.removeItem(at: file)
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: file.path, contents: Data())
        }
        if on && !config.enabled {
            problem = "clips are off in the config: [clips] enabled = true"
            onFailed?(problem!)
            return
        }
        apply(config)
    }

    public func stop() { stopAll() }

    private func stopAll() {
        for token in appWatch { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        appWatch.removeAll()
        retry?.cancel()
        retry = nil
        recorder.stop()
        recording = false
        voice?.stop()
        voice = nil
        listening = false
    }

    // MARK: recording

    private func startRecording() {
        guard !starting else { return }
        starting = true
        let settings = config.recorderSettings
        let microphone = micWanted
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.recorder.start(settings, microphone: microphone)
                self.starting = false
                self.recording = true
                self.problem = nil
                self.followMic()
                Self.log("recording \(settings.height)p\(settings.fps)\(settings.hevc ? " hevc" : "")\(settings.mic ? " +mic" : ""), keeping \(Int(self.config.seconds)) s")
            } catch {
                self.starting = false
                self.recording = false
                self.problem = error.localizedDescription
                Self.log("can't record: \(error.localizedDescription)")
                self.scheduleRetry()
            }
        }
    }

    /// The stream went down by itself (the display slept, a permission was
    /// pulled): try again in a while.
    private func streamStopped(_ error: Error?) {
        recording = false
        problem = error?.localizedDescription
        Self.log("recording stopped: \(error?.localizedDescription ?? "no reason given")")
        scheduleRetry()
    }

    private func scheduleRetry() {
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.config.enabled, !self.paused, !self.recording else { return }
            self.startRecording()
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    // MARK: your voice

    /// The mic belongs in clips now: it's on, and one of `mic_apps` (if
    /// any are named) is open.
    var micWanted: Bool {
        guard config.mic else { return false }
        guard !config.micApps.isEmpty else { return true }
        let wanted = config.micApps.map { $0.lowercased() }
        return NSWorkspace.shared.runningApplications.contains { app in
            wanted.contains(app.localizedName?.lowercased() ?? "") || wanted.contains(app.bundleIdentifier?.lowercased() ?? "")
        }
    }

    private func watchApps() {
        guard appWatch.isEmpty, config.mic, !config.micApps.isEmpty else { return }
        let centre = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            appWatch.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.followMic()
            })
        }
    }

    /// Turn the mic on or off to match `micWanted`.
    private func followMic() {
        let on = micWanted
        guard recording, recorder.microphone != on else { return }
        Task { @MainActor [weak self] in
            do {
                try await self?.recorder.setMicrophone(on)
                Self.log(on ? "recording your voice too" : "not recording your voice")
            } catch {
                Self.log("can't \(on ? "start" : "stop") the mic: \(error.localizedDescription)")
            }
        }
    }

    // MARK: listening

    private func startVoice() {
        let voice = ClipVoice(phrase: ClipPhrase(config.phrase), language: config.language)
        voice.onHeard = { [weak self] in
            Self.log("heard \"\(self?.config.phrase ?? "")\"")
            self?.save()
        }
        voice.onState = { [weak self] state in
            guard let self else { return }
            self.listening = state == .listening
            if case .unavailable(let why) = state {
                self.problem = why
                Self.log("can't listen: \(why)")
                // said once, not at every retry
                if self.toldProblem != why {
                    self.toldProblem = why
                    self.onFailed?("Can't listen for \"\(self.config.phrase)\": \(why)")
                }
            } else if state == .listening, self.problem == self.toldProblem {
                self.problem = nil
                self.toldProblem = nil
            }
        }
        self.voice = voice
        voice.start()
    }

    // MARK: saving

    /// Save the last `seconds` (all that's kept, by default).
    public func save(seconds: Double? = nil) {
        guard recording else {
            let why = problem ?? (config.enabled ? (paused ? "clips are paused" : "not recording yet") : "clips are off in the config")
            onFailed?(why)
            return
        }
        // one clip per breath: the phrase can be heard twice over
        guard !saving, Date().timeIntervalSince(lastSave) > 2 else { return }
        saving = true
        lastSave = Date()
        if !config.sound.isEmpty { NSSound(named: NSSound.Name(config.sound))?.play() }

        let length = min(seconds ?? config.seconds, config.seconds)
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Clip"
        let directory = URL(fileURLWithPath: (config.directory as NSString).expandingTildeInPath, isDirectory: true)
        let url = directory.appendingPathComponent(Self.fileName(app: app, date: Date()))
        let buffer = buffer
        writeQueue.async { [weak self] in
            let result: Result<Double, Error> = Result {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                return try buffer.write(last: length, to: url)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.saving = false
                switch result {
                case .success(let seconds):
                    Self.log("saved \(url.path) (\(String(format: "%.1f", seconds)) s)")
                    self.flash()
                    self.onSaved?(url, seconds, app)
                case .failure(let error):
                    Self.log("save failed: \(error.localizedDescription)")
                    self.onFailed?(error.localizedDescription)
                }
            }
        }
    }

    private func flash() {
        justSaved = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.justSaved = false }
    }

    /// `Minecraft 2026-12-17 21.04.33.mp4`: the app in front, then when.
    static func fileName(app: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = app.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return "\(name) \(formatter.string(from: date)).mp4"
    }

    /// `kshell clips`: how it's doing, `key=value` lines.
    public func status() -> String {
        [
            "enabled=\(config.enabled)",
            "paused=\(paused)",
            "recording=\(recording)",
            "listening=\(listening)",
            "held=\(String(format: "%.1f", buffer.held))",
            "tracks=\(buffer.summary)",
            "mic=\(recorder.microphone ? "on" : "off")\(config.mic ? "" : " (mic = false)")",
            "voice=\(voice?.summary ?? "off")",
            "seconds=\(Int(config.seconds))",
            "phrase=\(config.phrase)",
            "directory=\(config.directory)",
            "problem=\(problem ?? "")",
        ].joined(separator: "\n")
    }

    static func log(_ line: String) {
        FileHandle.standardError.write(Data("kshell: clips: \(line)\n".utf8))
    }
}
