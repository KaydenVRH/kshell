import AppKit
import ImageIO

/// One wallpaper on wallhaven.cc.
public struct WallhavenItem: Decodable, Hashable, Identifiable {
    public let id: String
    /// The full picture.
    public let path: String
    public let resolution: String
    public let favorites: Int
    public let views: Int
    public let category: String
    public let colors: [String]
    public let fileType: String
    public let thumbs: Thumbs

    public struct Thumbs: Decodable, Hashable {
        public let large: String
        public let original: String
        public let small: String
    }

    enum CodingKeys: String, CodingKey {
        case id, path, resolution, favorites, views, category, colors, thumbs
        case fileType = "file_type"
    }

    var fileExtension: String {
        let ext = URL(string: path)?.pathExtension.lowercased() ?? ""
        return ext.isEmpty ? (fileType.contains("png") ? "png" : "jpg") : ext
    }
}

/// How wallhaven orders what it finds.
public enum WallhavenSort: String, CaseIterable {
    case toplist, hot, latest, random

    var label: String {
        switch self {
        case .toplist: "Top"
        case .hot: "Hot"
        case .latest: "Latest"
        case .random: "Random"
        }
    }

    var api: String { self == .latest ? "date_added" : rawValue }
}

/// wallhaven.cc's public search: safe-for-work wallpapers — general ones, and
/// anime when asked — big enough for the screen. No account or key — the API allows 45 requests
/// a minute without one, far more than a person browsing makes.
public enum Wallhaven {
    public struct Page {
        public var items: [WallhavenItem]
        public var last: Int
        public var seed: String?
    }

    /// The colours wallhaven can search by; `nearest` picks one for a theme.
    static let colours = [
        "660000", "990000", "cc0000", "cc3333", "ea4c88", "993399", "663399", "333399", "0066cc", "0099cc",
        "66cccc", "77cc33", "669900", "336600", "666600", "999900", "cccc33", "ffff00", "ffcc33", "ff9900",
        "ff6600", "cc6633", "996633", "663300", "000000", "999999", "cccccc", "ffffff", "424153",
    ]

    /// The search colour closest to `hex`, by eye.
    static func nearest(to hex: String) -> String? {
        guard let target = OKLab(hex: hex) else { return nil }
        return colours.min { a, b in
            (OKLab(hex: a)?.distance(target) ?? 9) < (OKLab(hex: b)?.distance(target) ?? 9)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "kshell"]
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    public static func search(query: String, sort: WallhavenSort, colour: String?, anime: Bool = false,
                              page: Int, seed: String?) async throws -> Page {
        var parts = URLComponents(string: "https://wallhaven.cc/api/v1/search")!
        var items = [
            URLQueryItem(name: "categories", value: anime ? "110" : "100"),
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "atleast", value: "2560x1440"),
            URLQueryItem(name: "ratios", value: "16x10,16x9"),
            URLQueryItem(name: "sorting", value: query.isEmpty ? sort.api : (sort == .toplist ? "relevance" : sort.api)),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        if sort == .toplist { items.append(URLQueryItem(name: "topRange", value: "1y")) }
        if !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
        if let colour { items.append(URLQueryItem(name: "colors", value: colour)) }
        if let seed, sort == .random { items.append(URLQueryItem(name: "seed", value: seed)) }
        parts.queryItems = items

        struct Response: Decodable {
            let data: [WallhavenItem]
            let meta: Meta
            struct Meta: Decodable {
                let lastPage: Int
                let seed: String?
                enum CodingKeys: String, CodingKey { case lastPage = "last_page", seed }
            }
        }
        let (data, response) = try await session.data(from: parts.url!)
        if let http = response as? HTTPURLResponse, http.statusCode == 429 {
            throw WallhavenError.busy
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return Page(items: decoded.data, last: decoded.meta.lastPage, seed: decoded.meta.seed)
    }

    enum WallhavenError: LocalizedError {
        case busy
        var errorDescription: String? { "wallhaven is busy — try again in a minute" }
    }

    // MARK: - pictures

    static var cache: URL {
        let url = KShellPaths.cacheDirectory.appendingPathComponent("wallhaven", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A card's thumbnail, from disk when it has been fetched before.
    static func thumbnail(_ item: WallhavenItem) async -> NSImage? {
        let file = cache.appendingPathComponent("\(item.id)-thumb.jpg")
        if let image = NSImage(contentsOf: file) { return image }
        guard let url = URL(string: item.thumbs.large),
              let (data, _) = try? await session.data(from: url),
              let image = NSImage(data: data) else { return nil }
        try? data.write(to: file)
        return image
    }

    /// The full picture, fetched once into the cache.
    static func original(_ item: WallhavenItem) async throws -> URL {
        let file = cache.appendingPathComponent("\(item.id).\(item.fileExtension)")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let url = URL(string: item.path) else { throw URLError(.badURL) }
        let (temporary, _) = try await session.download(from: url)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
        return file
    }

    /// The full picture saved into `folder`, where it joins your own.
    static func save(_ item: WallhavenItem, into folder: URL) async throws -> URL {
        let source = try await original(item)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("wallhaven-\(item.id).\(item.fileExtension)")
        if !FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.copyItem(at: source, to: target)
        }
        return target
    }

    /// A picture file shrunk to `maxPixel` across, for showing big.
    static func downsampled(_ url: URL, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
