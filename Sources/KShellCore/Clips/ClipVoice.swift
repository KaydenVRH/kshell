import AVFoundation
import Speech

/// Listens on the default mic for the phrase that saves a clip.
///
/// Recognition runs on the Mac (`requiresOnDeviceRecognition`): nothing said
/// leaves it, and there's no time limit on listening. One recognition task
/// doesn't run forever, though: its transcript grows with everything said, so
/// a fresh task takes over every so often, and as soon as the phrase is heard
/// (the old transcript would still end with it).
final class ClipVoice {
    enum State: Equatable {
        case off
        case listening
        /// Why it can't listen: no permission, or no on-device speech.
        case unavailable(String)
    }

    var phrase: ClipPhrase
    /// The phrase was heard. Main thread.
    var onHeard: (() -> Void)?
    /// Main thread.
    var onState: ((State) -> Void)?
    private(set) var state = State.off {
        didSet { if state != oldValue { onState?(state) } }
    }

    private let language: String
    private var recognizer: SFSpeechRecognizer?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Which task is the current one: an old task's last words (it's
    /// cancelled as the next starts) are ignored.
    private var generation = 0
    private let lock = NSLock()
    /// What the mic has sent, for `kshell clips`.
    private var buffers = 0
    private var peak: Float = 0
    private(set) var results = 0
    private(set) var lastError: String?

    var summary: String {
        lock.lock()
        defer { lock.unlock() }
        let db = peak > 0 ? 20 * log10(peak) : -120
        return "mic_buffers=\(buffers) mic_peak=\(String(format: "%.0f", db))dB results=\(results) error=\(lastError ?? "")"
    }
    private var renew: Timer?
    private var wanted = false
    private var configWatch: NSObjectProtocol?

    static let dictationOff = "macOS's speech recognition needs Dictation on: System Settings → Keyboard → Dictation"

    /// A task gives way to a new one after this long.
    static let taskLength: TimeInterval = 45

    init(phrase: ClipPhrase, language: String) {
        self.phrase = phrase
        self.language = language
    }

    deinit { stop() }

    func start() {
        guard !wanted else { return }
        wanted = true
        authorise { [weak self] problem in
            guard let self, self.wanted else { return }
            if let problem {
                self.state = .unavailable(problem)
                return
            }
            self.begin()
        }
    }

    func stop() {
        wanted = false
        renew?.invalidate()
        renew = nil
        if let configWatch { NotificationCenter.default.removeObserver(configWatch) }
        configWatch = nil
        endTask()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        state = .off
    }

    // MARK: permission

    /// The mic, then speech recognition; `done` gets why not, or nil.
    private func authorise(_ done: @escaping (String?) -> Void) {
        let main: (String?) -> Void = { problem in DispatchQueue.main.async { done(problem) } }
        func speech() {
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: main(nil)
            case .notDetermined:
                SFSpeechRecognizer.requestAuthorization { status in
                    main(status == .authorized ? nil : "speech recognition isn't allowed (System Settings → Privacy & Security)")
                }
            default: main("speech recognition isn't allowed (System Settings → Privacy & Security)")
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: speech()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                if granted { speech() } else { main("the microphone isn't allowed (System Settings → Privacy & Security)") }
            }
        default: main("the microphone isn't allowed (System Settings → Privacy & Security)")
        }
    }

    // MARK: listening

    private func begin() {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language))
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            state = .unavailable("no on-device speech for \(language): download it in System Settings → Keyboard → Dictation")
            return
        }
        self.recognizer = recognizer

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            state = .unavailable("no microphone")
            retry(after: 5)
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            self.request?.append(buffer)
            self.buffers += 1
            if let data = buffer.floatChannelData?[0] {
                var peak: Float = 0
                for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
                self.peak = max(self.peak * 0.995, peak)
            }
            self.lock.unlock()
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            state = .unavailable("the microphone wouldn't start: \(error.localizedDescription)")
            retry(after: 5)
            return
        }
        self.engine = engine

        // Another mic plugged in or chosen, or the format changed: start over
        // on whatever the default is now.
        configWatch = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.restart() }

        newTask()
        state = .listening
        renew = Timer.scheduledTimer(withTimeInterval: Self.taskLength, repeats: true) { [weak self] _ in self?.newTask() }
    }

    private func restart() {
        guard wanted else { return }
        stop()
        wanted = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.wanted else { return }
            self.begin()
        }
    }

    private func retry(after seconds: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.wanted, self.engine == nil else { return }
            self.begin()
        }
    }

    private func endTask() {
        lock.lock()
        let request = request, task = task
        self.request = nil
        self.task = nil
        generation += 1
        lock.unlock()
        request?.endAudio()
        task?.cancel()
    }

    /// A fresh transcript: the old task ends, a new one takes the mic.
    private func newTask() {
        guard wanted, let recognizer, engine != nil else { return }
        endTask()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        request.taskHint = .search
        // a name the recogniser might otherwise spell some other way
        request.contextualStrings = [phrase.words.joined(separator: " ")] + phrase.words.map { $0.capitalized }

        lock.lock()
        let mine = generation
        self.request = request
        lock.unlock()

        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            if let result, Self.hearing { Self.note(result.bestTranscription.formattedString) }
            if result != nil { self?.results += 1 }
            if let error { self?.lastError = (error as NSError).domain + " \((error as NSError).code): " + error.localizedDescription }
            let heard = result.map { result in
                result.transcriptions.contains { self?.phrase.ends($0.formattedString) ?? false }
            } ?? false
            let over = error != nil || (result?.isFinal ?? false)
            // macOS's speech only runs while Dictation is on
            let dictationOff = (error as NSError?).map { $0.domain == "kLSRErrorDomain" && $0.code == 201 } ?? false
            DispatchQueue.main.async {
                guard let self, self.wanted, self.current(mine) else { return }
                if result != nil, self.state != .listening { self.state = .listening }
            }
            guard heard || over else { return }
            DispatchQueue.main.async {
                guard let self, self.wanted, self.current(mine) else { return }
                if dictationOff {
                    self.state = .unavailable(Self.dictationOff)
                    self.endTask()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.newTask() }
                } else if heard {
                    self.newTask()
                    self.onHeard?()
                } else {
                    // the task ended on its own (a long silence, a hiccup):
                    // the next one picks up
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                        guard let self, self.current(mine) else { return }
                        self.newTask()
                    }
                }
            }
        }
        lock.lock()
        if generation == mine { self.task = task } else { task.cancel() }
        lock.unlock()
    }

    /// `touch /tmp/kshell-clips-heard.log` writes what's heard into it, to see
    /// why the phrase isn't caught; nothing is written without it.
    static let hearingLog = "/tmp/kshell-clips-heard.log"
    static var hearing: Bool { FileManager.default.fileExists(atPath: hearingLog) }

    private static func note(_ text: String) {
        guard let file = FileHandle(forWritingAtPath: hearingLog) else { return }
        file.seekToEndOfFile()
        file.write(Data("\(Date()) \(text)\n".utf8))
        try? file.close()
    }

    private func current(_ generation: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == self.generation
    }
}
