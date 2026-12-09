import AppKit
import ImageIO
import SwiftUI

/// A selectable wallpaper (image, or a video for the live-wallpaper engine).
public struct WallpaperItem: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let url: URL
    public let isVideo: Bool
    public let image: NSImage?

    public static func == (lhs: WallpaperItem, rhs: WallpaperItem) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Finds wallpapers in a set of directories.
public enum WallpaperCatalog {
    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp",
    ]
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// Decoded previews, keyed by path. Wallpaper files can be tens of MB, so we
    /// downsample once instead of decoding the full image on every open — that
    /// decode was slow enough to swallow the panel's slide-in animation.
    private static let cacheLock = NSLock()
    private static var thumbnails: [String: NSImage?] = [:]

    public static func load(directories: [URL]) -> [WallpaperItem] {
        var seen = Set<String>()
        var items: [WallpaperItem] = []

        for directory in directories {
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
                continue
            }
            for entry in entries {
                let ext = (entry as NSString).pathExtension.lowercased()
                let isVideo = videoExtensions.contains(ext)
                let isImage = imageExtensions.contains(ext)
                guard isVideo || isImage else { continue }

                let url = directory.appendingPathComponent(entry)
                guard seen.insert(url.path).inserted else { continue }
                items.append(WallpaperItem(
                    id: url.path,
                    name: (entry as NSString).deletingPathExtension,
                    url: url,
                    isVideo: isVideo,
                    image: isImage ? thumbnail(for: url) : nil
                ))
            }
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// A downsampled preview for `url`, built once and cached.
    static func thumbnail(for url: URL, maxPixel: Int = 512) -> NSImage? {
        let key = "\(url.path)@\(maxPixel)"

        cacheLock.lock()
        if let cached = thumbnails[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let image = makeThumbnail(url: url, maxPixel: maxPixel)

        cacheLock.lock()
        thumbnails[key] = image
        cacheLock.unlock()
        return image
    }

    private static func makeThumbnail(url: URL, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

/// A slow pan and zoom over a still, so a preview feels alive. Each picture
/// drifts its own way.
struct KenBurns<Content: View>: View {
    let seed: String
    @ViewBuilder let content: Content

    @State private var drifted = false

    var body: some View {
        let direction: CGFloat = seed.hashValue % 2 == 0 ? 1 : -1
        content
            .scaleEffect(drifted ? 1.14 : 1.02)
            .offset(x: drifted ? 10 * direction : -10 * direction, y: drifted ? -6 : 4)
            .onAppear {
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drifted = true }
            }
    }
}
