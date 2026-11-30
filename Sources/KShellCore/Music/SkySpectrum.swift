import Combine
import Foundation

/// The player's spectrum, handed to lwp for the wallpaper to draw
/// (`[visualiser] placement = "wallpaper"`): Eclipse turns it into a ring of
/// bars round the sun.
///
/// `/tmp/lwp/spectrum` is 136 bytes, rewritten in place as the bands arrive
/// (45 times a second): when they were taken (unix seconds, a little-endian
/// f64), then 32 bands, 0…1, lowest first (f32s). lwp reads it each frame and
/// lets bands older than a moment fall away, so a player that stops, or a shell
/// that dies, leaves no frozen ring behind.
public final class SkySpectrum {
    public static let shared = SkySpectrum()
    static let path = "/tmp/lwp/spectrum"
    static let bands = 32

    private var watch: AnyCancellable?
    private var file: FileHandle?

    public var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { start() } else { stop() }
        }
    }

    private func start() {
        watch = MusicPlayer.shared.spectrum.$bands
            .sink { [weak self] values in self?.write(values) }
    }

    private func stop() {
        watch = nil
        try? file?.close()
        file = nil
    }

    /// `values` folded (or spread) into 32 bands.
    static func fold(_ values: [Float]) -> [Float] {
        guard !values.isEmpty else { return Array(repeating: 0, count: bands) }
        return (0..<bands).map { k in
            let from = k * values.count / bands
            let to = max(from + 1, (k + 1) * values.count / bands)
            let slice = values[from..<min(to, values.count)]
            return slice.max() ?? 0
        }
    }

    private func write(_ values: [Float]) {
        if file == nil {
            try? FileManager.default.createDirectory(atPath: "/tmp/lwp", withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: Self.path) {
                FileManager.default.createFile(atPath: Self.path, contents: nil)
            }
            file = FileHandle(forWritingAtPath: Self.path)
        }
        guard let file else { return }
        var data = Data(capacity: 8 + Self.bands * 4)
        withUnsafeBytes(of: Date().timeIntervalSince1970.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        for band in Self.fold(values) {
            withUnsafeBytes(of: min(max(band, 0), 1).bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        try? file.seek(toOffset: 0)
        try? file.write(contentsOf: data)
    }
}
