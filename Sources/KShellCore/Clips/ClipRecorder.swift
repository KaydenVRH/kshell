import AppKit
import CoreMedia
import ScreenCaptureKit
import VideoToolbox

/// Records the main display — the picture, what the Mac plays, and the mic
/// when asked — into a `ClipBuffer`, all the time it runs.
///
/// ScreenCaptureKit hands over frames as the screen changes (nothing while it
/// stands still); the hardware encoder turns each into H.264 or HEVC straight
/// away, with a keyframe every second so a clip can start within a second of
/// where it's asked to. The sound is kept as it comes.
final class ClipRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    struct Settings: Equatable {
        var fps = 60
        /// Height of the picture, in pixels; 0 records the display's own.
        var height = 1080
        /// Megabits a second; 0 picks one from the size and the rate.
        var bitrate: Double = 0
        var hevc = false
        /// Whether the mic may be recorded at all; `setMicrophone` turns it
        /// on and off as it runs.
        var mic = false
    }

    let buffer: ClipBuffer
    /// The stream ended without being asked to (the display went away, the
    /// permission was taken back). Main thread.
    var onStopped: ((Error?) -> Void)?

    private(set) var settings = Settings()
    private var stream: SCStream?
    private var configuration: SCStreamConfiguration?
    /// The mic is being recorded.
    private(set) var microphone = false
    private var encoder: VTCompressionSession?
    private var size = CGSize.zero
    private let queue = DispatchQueue(label: "kshell.clips.capture", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "kshell.clips.audio", qos: .userInitiated)

    init(buffer: ClipBuffer) {
        self.buffer = buffer
    }

    var running: Bool { stream != nil }

    enum RecorderError: LocalizedError {
        case permission, noDisplay, encoder(OSStatus)

        var errorDescription: String? {
            switch self {
            case .permission: "kshell needs Screen Recording (System Settings → Privacy & Security)"
            case .noDisplay: "no display to record"
            case .encoder(let status): "the video encoder wouldn't start (\(status))"
            }
        }
    }

    func start(_ settings: Settings, microphone: Bool = false) async throws {
        stop()
        guard CGPreflightScreenCaptureAccess() else { throw RecorderError.permission }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let main = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == main }) ?? content.displays.first else {
            throw RecorderError.noDisplay
        }

        // The size: the display's own pixels, or scaled to `height`, even on
        // both sides (the encoder wants that).
        let points = CGSize(width: display.width, height: display.height)
        let native = CGDisplayCopyDisplayMode(display.displayID).map { CGFloat($0.pixelHeight) } ?? points.height * 2
        let height = settings.height > 0 ? min(CGFloat(settings.height), native) : native
        let width = (points.width / points.height * height / 2).rounded() * 2
        size = CGSize(width: width, height: (height / 2).rounded() * 2)

        let config = SCStreamConfiguration()
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(settings.fps))
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.colorSpaceName = CGColorSpace.sRGB
        config.queueDepth = 6
        config.showsCursor = true
        config.capturesAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.excludesCurrentProcessAudio = false
        if #available(macOS 15.0, *), settings.mic, microphone {
            config.captureMicrophone = true
        }

        let encoder = try makeEncoder(settings)
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        if #available(macOS 15.0, *), settings.mic {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: audioQueue)
        }
        buffer.clear()
        self.settings = settings
        queue.sync { self.encoder = encoder }
        try await stream.startCapture()
        self.stream = stream
        self.configuration = config
        if #available(macOS 15.0, *) { self.microphone = config.captureMicrophone }
    }

    /// Record the mic, or stop, without starting over (what's held stays).
    func setMicrophone(_ on: Bool) async throws {
        guard #available(macOS 15.0, *), settings.mic, let stream, let configuration,
              configuration.captureMicrophone != on else { return }
        configuration.captureMicrophone = on
        try await stream.updateConfiguration(configuration)
        microphone = on
    }

    func stop() {
        let stream = stream
        self.stream = nil
        configuration = nil
        microphone = false
        stream?.stopCapture { _ in }
        queue.sync {
            if let encoder {
                VTCompressionSessionCompleteFrames(encoder, untilPresentationTimeStamp: .invalid)
                VTCompressionSessionInvalidate(encoder)
            }
            encoder = nil
        }
        buffer.clear()
    }

    private func makeEncoder(_ settings: Settings) throws -> VTCompressionSession {
        var made: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(size.width), height: Int32(size.height),
            codecType: settings.hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264,
            encoderSpecification: [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        guard status == noErr, let session = made else { throw RecorderError.encoder(status) }

        // About a tenth of a bit a pixel for H.264 (HEVC needs less): 1080p60
        // comes to some 11 Mb/s, the kind of clip that still looks sharp.
        let auto = Double(size.width * size.height) * Double(settings.fps) * (settings.hevc ? 0.07 : 0.1)
        let bits = settings.bitrate > 0 ? settings.bitrate * 1_000_000 : auto
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 1.0,
            kVTCompressionPropertyKey_ExpectedFrameRate: settings.fps,
            kVTCompressionPropertyKey_AverageBitRate: Int(bits),
            kVTCompressionPropertyKey_ProfileLevel: settings.hevc
                ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel,
        ]
        for (key, value) in properties {
            VTSessionSetProperty(session, key: key, value: value as CFTypeRef)
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
        return session
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid else { return }
        switch type {
        case .screen:
            encode(sample)
        case .audio:
            buffer.append(sample, to: .audio)
        default:
            if #available(macOS 15.0, *), type == .microphone { buffer.append(sample, to: .mic) }
        }
    }

    /// A new frame, into the encoder; what comes out goes into the buffer.
    private func encode(_ sample: CMSampleBuffer) {
        guard let encoder, let image = sample.imageBuffer,
              let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let buffer = buffer
        VTCompressionSessionEncodeFrame(encoder, imageBuffer: image, presentationTimeStamp: sample.presentationTimeStamp,
                                        duration: .invalid, frameProperties: nil, infoFlagsOut: nil) { status, _, encoded in
            guard status == noErr, let encoded else { return }
            buffer.append(encoded, to: .video)
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stream === stream else { return }
            self.stop()
            self.onStopped?(error)
        }
    }
}
