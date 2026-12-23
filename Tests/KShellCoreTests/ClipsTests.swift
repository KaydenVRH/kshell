import AVFoundation
import VideoToolbox
import XCTest
@testable import KShellCore

final class ClipsTests: XCTestCase {

    // MARK: the phrase

    /// The recogniser writes what it hears with capitals and punctuation, and
    /// runs it on from whatever was said before: only the end counts.
    func testThePhraseIsHeardAtTheEndOfWhatWasSaid() {
        let phrase = ClipPhrase("jarvis, clip that")
        XCTAssertEqual(phrase.words, ["jarvis", "clip", "that"])
        XCTAssertTrue(phrase.ends("Jarvis, clip that."))
        XCTAssertTrue(phrase.ends("oh my god did you see that jarvis clip that"))
        XCTAssertTrue(phrase.ends("Jarvis clip that"))
        XCTAssertFalse(phrase.ends("jarvis clip that and then we go left"))
        XCTAssertFalse(phrase.ends("clip that"))
        XCTAssertFalse(phrase.ends(""))
    }

    /// A long word may be heard a letter off; a short one must be exact, or
    /// "clip this" or "slip that" would save clips.
    func testOnlyLongWordsMayBeALetterOff() {
        let phrase = ClipPhrase("jarvis, clip that")
        XCTAssertTrue(phrase.ends("Jervis, clip that"))
        XCTAssertFalse(phrase.ends("Jarvis, clip this"))
        XCTAssertFalse(phrase.ends("Jarvis, slip that"))
        XCTAssertFalse(phrase.ends("Harvey's clip that"))
        XCTAssertEqual(ClipPhrase.distance("jarvis", "jervis"), 1)
        XCTAssertEqual(ClipPhrase.distance("kitten", "sitting"), 3)
    }

    // MARK: the config

    func testClipsAreOffUntilTheConfigTurnsThemOn() throws {
        XCTAssertFalse(try ShellConfig.parse(toml: "").clips.enabled)
        let config = try ShellConfig.parse(toml: """
        [clips]
        enabled = true
        seconds = 9999
        phrase = "computer, save it"
        fps = 30
        resolution = 0
        codec = "HEVC"
        mic = true
        """).clips
        XCTAssertTrue(config.enabled)
        XCTAssertEqual(config.seconds, 300, "capped at five minutes")
        XCTAssertEqual(config.phrase, "computer, save it")
        XCTAssertEqual(config.recorderSettings,
                       ClipRecorder.Settings(fps: 30, height: 0, bitrate: 0, hevc: true, mic: true))
        let voice = try ShellConfig.parse(toml: "[clips]\nmic = true\nmic_apps = [\"Discord\", \"Vesktop\"]\nmic_volume = 9").clips
        XCTAssertEqual(voice.micApps, ["Discord", "Vesktop"])
        XCTAssertEqual(voice.micVolume, 4, "capped")
        // a phrase of no words keeps the default
        XCTAssertEqual(try ShellConfig.parse(toml: "[clips]\nphrase = \", .\"").clips.phrase, "jarvis, clip that")
    }

    func testAClipIsNamedForTheAppInFront() {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 12; parts.day = 17; parts.hour = 21; parts.minute = 4; parts.second = 33
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(Clips.fileName(app: "Minecraft", date: date), "Minecraft 2026-12-17 21.04.33.mp4")
        XCTAssertEqual(Clips.fileName(app: "AC/DC: Live", date: date), "AC-DC- Live 2026-12-17 21.04.33.mp4")
    }

    // MARK: the buffer

    /// Real encoded frames and sound, the last few seconds of them written
    /// out: the clip is as long as asked, starts on a keyframe, and has both
    /// tracks. Only what's kept is kept.
    func testTheBufferKeepsTheLastSecondsAndWritesThemOut() throws {
        let fps = 30
        let buffer = ClipBuffer(seconds: 4)
        let session = try makeEncoder(width: 320, height: 180, fps: fps)
        defer { VTCompressionSessionInvalidate(session) }

        // ten seconds of frames, ending now, on the clock ScreenCaptureKit uses
        let frames = 10 * fps
        let start = ClipBuffer.now - CMTime(seconds: 10, preferredTimescale: 600)
        for index in 0..<frames {
            let pts = start + CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))
            let image = try pixelBuffer(width: 320, height: 180, shade: UInt8(index % 255))
            VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: pts,
                                            duration: .invalid, frameProperties: nil, infoFlagsOut: nil) { status, _, sample in
                guard status == noErr, let sample else { return }
                buffer.append(sample, to: .video)
            }
            if index % 3 == 0 { buffer.append(try silence(at: pts, frames: 1600), to: .audio) }
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)

        XCTAssertLessThanOrEqual(buffer.held, 4)
        XCTAssertGreaterThan(buffer.held, 3)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kshell-clip-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let length = try buffer.write(last: 3, to: url)
        XCTAssertEqual(length, 3, accuracy: 0.1)

        let asset = AVURLAsset(url: url)
        let semaphore = DispatchSemaphore(value: 0)
        var duration = 0.0, videoTracks = 0, audioTracks = 0
        Task {
            duration = (try? await asset.load(.duration).seconds) ?? 0
            videoTracks = (try? await asset.loadTracks(withMediaType: .video).count) ?? 0
            audioTracks = (try? await asset.loadTracks(withMediaType: .audio).count) ?? 0
            semaphore.signal()
        }
        semaphore.wait()
        XCTAssertEqual(duration, 3, accuracy: 0.25)
        XCTAssertEqual(videoTracks, 1)
        XCTAssertEqual(audioTracks, 1)
    }

    /// Your voice (a 24 kHz mono mic, as AirPods send it) goes into the
    /// same track as the Mac's sound: at the moment it was said, in both
    /// ears, as loud as asked, and never past full scale.
    func testYourVoiceIsMixedIntoTheMacsSound() throws {
        let start = CMTime(seconds: 100, preferredTimescale: 48_000)
        let end = start + CMTime(seconds: 1, preferredTimescale: 48_000)
        let sound = [try constant(0.5, at: start, frames: 4800, rate: 48_000, channels: 2)]
        // a tenth of a second of voice, half a second in
        let said = start + CMTime(seconds: 0.5, preferredTimescale: 48_000)
        let voice = [try constant(0.25, at: said, frames: 2400, rate: 24_000, channels: 1),
                     try constant(0.9, at: said + CMTime(seconds: 0.2, preferredTimescale: 48_000),
                                  frames: 2400, rate: 24_000, channels: 1)]
        let mixed = ClipBuffer.mix(sound, voice: voice, gain: 2, from: start, to: end)

        var left: [Float] = [], right: [Float] = []
        for buffer in mixed {
            let (rate, channels) = try XCTUnwrap(ClipBuffer.floats(buffer))
            XCTAssertEqual(rate, 48_000)
            XCTAssertEqual(channels.count, 2)
            left += channels[0]
            right += channels[1]
        }
        XCTAssertEqual(left.count, 48_000, "a second, gaps and all")
        XCTAssertEqual(left[100], 0.5, accuracy: 0.001, "the Mac's sound")
        XCTAssertEqual(left[12_000], 0, accuracy: 0.001, "silence where nothing came")
        XCTAssertEqual(left[24_000 + 100], 0.5, accuracy: 0.001, "the voice, twice as loud")
        XCTAssertEqual(right[24_000 + 100], 0.5, accuracy: 0.001, "in both ears")
        XCTAssertEqual(left[24_000 + 4800 + 100], 0, accuracy: 0.001, "the voice lasts its tenth of a second")
        XCTAssertEqual(left[24_000 + 9600 + 100], 1, accuracy: 0.001, "0.9 × 2 stops at full scale")
        XCTAssertTrue(ClipBuffer.mix([], voice: [], gain: 1, from: start, to: end).isEmpty)
    }

    func testNothingHeldIsNothingToWrite() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kshell-none.mp4")
        XCTAssertThrowsError(try ClipBuffer(seconds: 5).write(last: 5, to: url))
    }

    // MARK: helpers

    private func makeEncoder(width: Int, height: Int, fps: Int) throws -> VTCompressionSession {
        var made: VTCompressionSession?
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                                codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                                imageBufferAttributes: nil, compressedDataAllocator: nil,
                                                outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        let session = try XCTUnwrap(made, "encoder: \(status)")
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 1.0 as CFNumber)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
        return session
    }

    private func pixelBuffer(width: Int, height: Int, shade: UInt8) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let image = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(image, [])
        memset(CVPixelBufferGetBaseAddress(image), Int32(shade), CVPixelBufferGetDataSize(image))
        CVPixelBufferUnlockBaseAddress(image, [])
        return image
    }

    /// `frames` of one value, at `rate` with `channels`.
    private func constant(_ value: Float, at pts: CMTime, frames: Int, rate: Double, channels: AVAudioChannelCount) throws -> CMSampleBuffer {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        pcm.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<Int(channels) {
            for i in 0..<frames { pcm.floatChannelData![channel][i] = value }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(rate)), presentationTimeStamp: pts,
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: format.formatDescription, sampleCount: frames, sampleTimingEntryCount: 1,
                             sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
                             sampleBufferOut: &sample)
        let made = try XCTUnwrap(sample)
        CMSampleBufferSetDataBufferFromAudioBufferList(made, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                       flags: 0, bufferList: pcm.audioBufferList)
        return made
    }

    /// Stereo float silence, as ScreenCaptureKit hands sound over.
    private func silence(at pts: CMTime, frames: Int) throws -> CMSampleBuffer {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        pcm.frameLength = AVAudioFrameCount(frames)
        var description: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: format.streamDescription, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: pts,
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: description, sampleCount: frames, sampleTimingEntryCount: 1,
                             sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
                             sampleBufferOut: &sample)
        let made = try XCTUnwrap(sample)
        CMSampleBufferSetDataBufferFromAudioBufferList(made, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                       flags: 0, bufferList: pcm.audioBufferList)
        return made
    }
}
