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
            return "\(name)=\(samples.count)/" + String(format: "%.1fs", (now - last.presentationTimeStamp).seconds)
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
        let frames = video, sound = audio, voice = mic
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

        // The sound from the start to the end, without gaps: nothing comes
        // while the Mac is quiet, and the writer, which keeps the tracks
        // abreast, would wait for the sound to catch up with the picture.
        func inRange(_ samples: [CMSampleBuffer]) -> [CMSampleBuffer] {
            Self.gapless(samples.filter { $0.presentationTimeStamp >= start && $0.presentationTimeStamp < end },
                         from: start, to: end)
        }
        var inputs: [(AVAssetWriterInput, [CMSampleBuffer])] = [(videoInput, timed)]
        for samples in [inRange(sound), inRange(voice)] where !samples.isEmpty {
            guard let format = samples[0].formatDescription,
                  let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { continue }
            let channels = min(max(Int(stream.mChannelsPerFrame), 1), 2)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: stream.mSampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: channels == 1 ? 96_000 : 160_000,
            ], sourceFormatHint: format)
            input.expectsMediaDataInRealTime = false
            guard writer.canAdd(input) else { continue }
            writer.add(input)
            inputs.append((input, samples))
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
    /// `samples` with silence wherever there's a gap of more than 20 ms
    /// between them, or before the first and after the last.
    static func gapless(_ samples: [CMSampleBuffer], from start: CMTime, to end: CMTime) -> [CMSampleBuffer] {
        guard let format = samples.first?.formatDescription,
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              stream.mFormatID == kAudioFormatLinearPCM, stream.mSampleRate > 0,
              let audioFormat = Optional(AVAudioFormat(cmAudioFormatDescription: format)) else { return samples }
        let rate = stream.mSampleRate
        let slack = CMTime(seconds: 0.02, preferredTimescale: 48_000)
        var out: [CMSampleBuffer] = []
        var cursor = start
        func fill(to target: CMTime) {
            while target - cursor > slack {
                let frames = min(Int(((target - cursor).seconds * rate).rounded()), 4800)
                guard frames > 0, let quiet = silence(audioFormat, format, at: cursor, frames: frames) else { return }
                out.append(quiet)
                cursor = cursor + CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(rate))
            }
        }
        for sample in samples {
            fill(to: sample.presentationTimeStamp)
            out.append(sample)
            let length = CMTime(value: CMTimeValue(sample.numSamples), timescale: CMTimeScale(rate))
            cursor = CMTimeMaximum(cursor, sample.presentationTimeStamp + length)
        }
        fill(to: end)
        return out
    }

    /// `frames` of silence in `format`, at `pts`.
    static func silence(_ format: AVAudioFormat, _ description: CMAudioFormatDescription,
                        at pts: CMTime, frames: Int) -> CMSampleBuffer? {
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        pcm.frameLength = AVAudioFrameCount(frames)
        for buffer in UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList) {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        return sample(pcm, description, at: pts)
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
