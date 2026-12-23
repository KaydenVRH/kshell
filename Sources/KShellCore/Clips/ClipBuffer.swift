import AVFoundation
import CoreMedia

/// The last stretch of the screen and its sound, held in memory until a clip
/// is asked for.
///
/// The video is kept already encoded (H.264 or HEVC, a keyframe every second),
/// so half a minute at 1080p is tens of megabytes, not gigabytes; the sound is
/// kept as it comes, plain PCM. Saving a clip copies the frames into an MP4
/// as they are, without encoding them again, and encodes only the sound to
/// AAC: it takes well under a second.
final class ClipBuffer {
    enum Track { case video, audio, mic }

    /// How much to keep, in seconds.
    var seconds: Double
    /// How loud your voice is in the mix.
    var micVolume: Float = 1

    private var video: [CMSampleBuffer] = []
    private var audio: [CMSampleBuffer] = []
    private var mic: [CMSampleBuffer] = []
    private let lock = NSLock()

    init(seconds: Double) {
        self.seconds = seconds
    }

    func append(_ sample: CMSampleBuffer, to track: Track) {
        guard sample.isValid, sample.presentationTimeStamp.isNumeric else { return }
        if track == .video {
            lock.lock()
            video.append(sample)
            trimVideo()
            lock.unlock()
            return
        }
        // The sound is copied: ScreenCaptureKit lends it out of a small pool,
        // and stops sending any once half a minute of it is held on to.
        guard let copy = Self.copy(sample) else { return }
        lock.lock()
        if track == .audio {
            audio.append(copy)
            Self.trim(&audio, keeping: seconds + 2)
        } else {
            mic.append(copy)
            Self.trim(&mic, keeping: seconds + 2)
        }
        lock.unlock()
    }

    func clear() {
        lock.lock()
        video.removeAll()
        audio.removeAll()
        mic.removeAll()
        lock.unlock()
    }

    /// Seconds of video held, from the first frame kept to now.
    var held: Double {
        lock.lock()
        defer { lock.unlock() }
        guard let first = video.first else { return 0 }
        return max(0, min(seconds, (Self.now - first.presentationTimeStamp).seconds))
    }

    /// What's held, per track: how many samples, and how long ago the
    /// newest came (`video=812/0.0s audio=1450/0.0s mic=0`).
    var summary: String {
        lock.lock()
        defer { lock.unlock() }
        let now = Self.now
        func line(_ name: String, _ samples: [CMSampleBuffer]) -> String {
            guard let last = samples.last else { return "\(name)=0" }
            var format = ""
            if name != "video", let description = last.formatDescription,
               let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                let float = stream.mFormatFlags & kAudioFormatFlagIsFloat != 0
                format = "(\(Int(stream.mSampleRate))Hz \(stream.mChannelsPerFrame)ch \(float ? "f" : "i")\(stream.mBitsPerChannel))"
            }
            return "\(name)=\(samples.count)/" + String(format: "%.1fs", (now - last.presentationTimeStamp).seconds) + format
        }
        return [line("video", video), line("audio", audio), line("mic", mic)].joined(separator: " ")
    }

    /// The host clock ScreenCaptureKit stamps its samples with.
    static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    /// Drop what's older than `seconds`, but never the keyframe the oldest
    /// frame still wanted is drawn from: frames are only whole from one.
    private func trimVideo() {
        guard let newest = video.last?.presentationTimeStamp else { return }
        let cutoff = newest - CMTime(seconds: seconds, preferredTimescale: 600)
        guard let keep = video.lastIndex(where: { $0.isKeyframe && $0.presentationTimeStamp <= cutoff }),
              keep > 0 else { return }
        video.removeFirst(keep)
    }

    private static func trim(_ samples: inout [CMSampleBuffer], keeping seconds: Double) {
        guard let newest = samples.last?.presentationTimeStamp else { return }
        let cutoff = newest - CMTime(seconds: seconds, preferredTimescale: 600)
        if let keep = samples.firstIndex(where: { $0.presentationTimeStamp >= cutoff }), keep > 0 {
            samples.removeFirst(keep)
        }
    }

    // MARK: - a clip

    enum ClipError: LocalizedError {
        case nothingYet
        case writer(String)

        var errorDescription: String? {
            switch self {
            case .nothingYet: "nothing recorded yet"
            case .writer(let why): why
            }
        }
    }

    /// Write the last `seconds` (up to what's held) to `url` as an MP4. Slow
    /// work: call it off the main thread. Returns how long the clip is.
    func write(last seconds: Double, to url: URL) throws -> Double {
        let end = Self.now
        let wanted = end - CMTime(seconds: seconds, preferredTimescale: 600)

        lock.lock()
        let frames = video, sound = audio, voice = mic, micVolume = micVolume
        lock.unlock()

        // From the last keyframe at or before the start wanted (or the first
        // one there is): the frames before the start are written too, for the
        // ones after them to be drawn from, and the edit list hides them.
        guard let from = frames.lastIndex(where: { $0.isKeyframe && $0.presentationTimeStamp <= wanted })
                ?? frames.firstIndex(where: \.isKeyframe) else { throw ClipError.nothingYet }
        let picked = Array(frames[from...])
        let start = max(wanted, picked[0].presentationTimeStamp)

        // Each frame lasts until the next; the last until now. ScreenCaptureKit
        // sends nothing while the screen stands still, so that can be long.
        var timed: [CMSampleBuffer] = []
        for (index, frame) in picked.enumerated() {
            let pts = frame.presentationTimeStamp
            let next = index + 1 < picked.count ? picked[index + 1].presentationTimeStamp : end
            var timing = CMSampleTimingInfo(duration: max(next - pts, CMTime(value: 1, timescale: 600)),
                                            presentationTimeStamp: pts, decodeTimeStamp: .invalid)
            var copy: CMSampleBuffer?
            CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: frame, sampleTimingEntryCount: 1,
                                                  sampleTimingArray: &timing, sampleBufferOut: &copy)
            if let copy { timed.append(copy) }
        }
        guard let videoFormat = timed.first?.formatDescription else { throw ClipError.nothingYet }

        try? FileManager.default.removeItem(at: url)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        } catch {
            throw ClipError.writer("can't write \(url.path): \(error.localizedDescription)")
        }
        // the index up front, so a clip plays while it's still uploading
        writer.shouldOptimizeForNetworkUse = true

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormat)
        videoInput.expectsMediaDataInRealTime = false
        writer.add(videoInput)

        // One sound track: the Mac's sound with your voice mixed in. A
        // second track would be lost wherever the clip is shared, since
        // Discord and browsers play only the first.
        var inputs: [(AVAssetWriterInput, [CMSampleBuffer])] = [(videoInput, timed)]
        let mixed = Self.mix(sound, voice: voice, gain: micVolume, from: start, to: end)
        if let format = mixed.first?.formatDescription {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: Self.mixRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 160_000,
            ], sourceFormatHint: format)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                inputs.append((input, mixed))
            }
        }

        guard writer.startWriting() else {
            throw ClipError.writer(writer.error?.localizedDescription ?? "the writer wouldn't start")
        }
        writer.startSession(atSourceTime: start)

        // Each track as the writer is ready for it. Not strictly in time
        // order: it keeps the tracks abreast as they come out of their
        // encoders, and the sound's runs a little behind, so the picture
        // waits until more sound has gone in.
        var next = Array(repeating: 0, count: inputs.count)
        var finished = Set<Int>()
        var idle = 0
        while zip(next, inputs).contains(where: { $0 < $1.1.count }) {
            var moved = false
            for (index, (input, samples)) in inputs.enumerated() {
                while next[index] < samples.count, input.isReadyForMoreMediaData {
                    guard input.append(samples[next[index]]) else {
                        writer.cancelWriting()
                        throw ClipError.writer(writer.error?.localizedDescription ?? "a frame wouldn't write")
                    }
                    next[index] += 1
                    moved = true
                }
                if next[index] == samples.count, finished.insert(index).inserted {
                    // done with this one: the others needn't keep pace with it
                    input.markAsFinished()
                }
            }
            if moved {
                idle = 0
                continue
            }
            guard writer.status == .writing, idle < 5000 else {
                writer.cancelWriting()
                throw ClipError.writer(writer.error?.localizedDescription ?? "the writer stalled")
            }
            usleep(1000)
            idle += 1
        }
        for (index, (input, _)) in inputs.enumerated() where !finished.contains(index) { input.markAsFinished() }
        writer.endSession(atSourceTime: end)

        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {
            throw ClipError.writer(writer.error?.localizedDescription ?? "the clip didn't finish")
        }
        return (end - start).seconds
    }
}

extension ClipBuffer {
    static let mixRate = 48_000.0

    /// The Mac's sound and your voice from `start` to `end`, mixed into one
    /// stereo stream at 48 kHz, cut into tenth-of-a-second buffers. Silence
    /// wherever nothing came (the Mac sends nothing while it's quiet); the
    /// voice in the middle, `gain` loud, in both ears; nothing past full
    /// scale. Empty when there's no sound at all.
    static func mix(_ sound: [CMSampleBuffer], voice: [CMSampleBuffer], gain: Float,
                    from start: CMTime, to end: CMTime) -> [CMSampleBuffer] {
        guard !sound.isEmpty || !voice.isEmpty else { return [] }
        let count = Int(((end - start).seconds * mixRate).rounded())
        guard count > 0 else { return [] }
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)

        /// Add `channels` (at `rate`) in at `pts`, resampled to 48 kHz.
        func add(_ channels: [[Float]], rate: Double, at pts: CMTime, gain: Float, mono: Bool) {
            guard let length = channels.first?.count, length > 0, rate > 0 else { return }
            let first = Int(((pts - start).seconds * mixRate).rounded())
            let step = rate / mixRate
            let frames = Int((Double(length) / step).rounded())
            let l = channels[0], r = channels.count > 1 ? channels[1] : channels[0]
            for frame in 0..<frames {
                let at = first + frame
                guard at >= 0 else { continue }
                guard at < count else { break }
                // linear between the two nearest samples
                let position = Double(frame) * step
                let index = min(Int(position), length - 1)
                let next = min(index + 1, length - 1)
                let t = Float(position - Double(index))
                let a = l[index] + (l[next] - l[index]) * t
                let b = r[index] + (r[next] - r[index]) * t
                if mono {
                    let v = (a + b) / 2 * gain
                    left[at] += v
                    right[at] += v
                } else {
                    left[at] += a * gain
                    right[at] += b * gain
                }
            }
        }
        for sample in sound where sample.presentationTimeStamp < end {
            if let (rate, channels) = floats(sample) { add(channels, rate: rate, at: sample.presentationTimeStamp, gain: 1, mono: false) }
        }
        for sample in voice where sample.presentationTimeStamp < end {
            if let (rate, channels) = floats(sample) { add(channels, rate: rate, at: sample.presentationTimeStamp, gain: gain, mono: true) }
        }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: mixRate, channels: 2) else { return [] }
        let description = format.formatDescription
        var out: [CMSampleBuffer] = []
        var offset = 0
        let chunk = Int(mixRate / 10)
        while offset < count {
            let frames = min(chunk, count - offset)
            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
                  let data = pcm.floatChannelData else { break }
            pcm.frameLength = AVAudioFrameCount(frames)
            for i in 0..<frames {
                data[0][i] = min(max(left[offset + i], -1), 1)
                data[1][i] = min(max(right[offset + i], -1), 1)
            }
            let pts = start + CMTime(value: CMTimeValue(offset), timescale: CMTimeScale(mixRate))
            if let made = sample(pcm, description, at: pts) { out.append(made) }
            offset += frames
        }
        return out
    }

    /// A sample's sound as floats, one array per channel, and its rate.
    static func floats(_ sample: CMSampleBuffer) -> (Double, [[Float]])? {
        guard let description = sample.formatDescription, sample.numSamples > 0 else { return nil }
        let source = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(sample.numSamples)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frames) else { return nil }
        pcm.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                           into: pcm.mutableAudioBufferList) == noErr else { return nil }
        var floats = pcm
        if source.commonFormat != .pcmFormatFloat32 || source.isInterleaved {
            // another layout (16-bit, interleaved): plain floats first
            guard let plain = AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: source.channelCount),
                  let converter = AVAudioConverter(from: source, to: plain),
                  let converted = AVAudioPCMBuffer(pcmFormat: plain, frameCapacity: frames),
                  (try? converter.convert(to: converted, from: pcm)) != nil else { return nil }
            floats = converted
        }
        guard let data = floats.floatChannelData else { return nil }
        let length = Int(floats.frameLength)
        let channels = (0..<Int(floats.format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: length)) }
        return (source.sampleRate, channels)
    }

    /// The sound in `sample`, in memory of its own.
    static func copy(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let description = sample.formatDescription, sample.numSamples > 0 else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(sample.numSamples)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        pcm.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                           into: pcm.mutableAudioBufferList) == noErr else { return nil }
        return Self.sample(pcm, description, at: sample.presentationTimeStamp)
    }

    /// A sample buffer holding a copy of `pcm`, at `pts`.
    private static func sample(_ pcm: AVAudioPCMBuffer, _ description: CMAudioFormatDescription,
                               at pts: CMTime) -> CMSampleBuffer? {
        let format = pcm.format
        let frames = Int(pcm.frameLength)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)),
                                        presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil,
                                   refcon: nil, formatDescription: description, sampleCount: frames,
                                   sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0,
                                   sampleSizeArray: nil, sampleBufferOut: &sample) == noErr, let sample,
              CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                             flags: 0, bufferList: pcm.audioBufferList) == noErr
        else { return nil }
        return sample
    }
}

extension CMSampleBuffer {
    /// Whether the frame is drawn without any other (a keyframe).
    var isKeyframe: Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(self, createIfNecessary: false) as? [[CFString: Any]],
              let first = attachments.first else { return true }
        return !(first[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)
    }
}

private func max(_ a: CMTime, _ b: CMTime) -> CMTime { CMTimeMaximum(a, b) }
