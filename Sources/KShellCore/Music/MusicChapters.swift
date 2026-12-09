import AVFoundation
import Foundation

/// One song inside a longer track: a full-album video's chapters, as yt-dlp
/// embeds them (`--add-metadata`) from the video's own timestamps.
public struct MusicChapter: Equatable, Sendable {
    public let title: String
    public let start: Double
    public let end: Double

    public var length: Double { max(0, end - start) }

    public init(title: String, start: Double, end: Double) {
        self.title = title
        self.start = start
        self.end = end
    }

    /// Which of `chapters` is playing at `seconds`.
    public static func index(in chapters: [MusicChapter], at seconds: Double) -> Int? {
        guard !chapters.isEmpty else { return nil }
        if let at = chapters.lastIndex(where: { $0.start <= seconds + 0.001 }) { return at }
        return 0
    }
}

/// Every track's chapters, read once from the file with AVFoundation and kept.
/// Reading is a look at the file's header, a few milliseconds a file.
public final class MusicChapters: ObservableObject {
    public static let shared = MusicChapters()

    /// Chapters by track path; an empty list for a track without any.
    @Published public private(set) var known: [String: [MusicChapter]] = [:]
    private var loading: [String: [([MusicChapter]) -> Void]] = [:]

    public func chapters(of path: String) -> [MusicChapter]? { known[path] }

    /// How many songs a track holds, when it holds more than one.
    public func songs(in path: String) -> Int? {
        guard let count = known[path]?.count, count > 1 else { return nil }
        return count
    }

    /// Read `path`'s chapters if they aren't known yet; `done` gets them on
    /// the main thread either way.
    public func load(_ path: String, done: (([MusicChapter]) -> Void)? = nil) {
        if let list = known[path] {
            done?(list)
            return
        }
        if loading[path] != nil {
            if let done { loading[path]?.append(done) }
            return
        }
        loading[path] = done.map { [$0] } ?? []
        let url = URL(fileURLWithPath: path)
        Task.detached(priority: .utility) {
            let list = await MusicChapters.read(url)
            await MainActor.run {
                self.known[path] = list
                let waiting = self.loading.removeValue(forKey: path) ?? []
                for callback in waiting { callback(list) }
            }
        }
    }

    static func read(_ url: URL) async -> [MusicChapter] {
        let asset = AVURLAsset(url: url)
        let locales = (try? await asset.load(.availableChapterLocales)) ?? []
        let locale = locales.first ?? Locale(identifier: "und")
        guard let groups = try? await asset.loadChapterMetadataGroups(
            withTitleLocale: locale, containingItemsWithCommonKeys: [.commonKeyTitle]
        ), groups.count > 1 else { return [] }
        var out: [MusicChapter] = []
        for (i, group) in groups.enumerated() {
            let item = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle).first
            let title = (try? await item?.load(.stringValue)) ?? nil
            let start = group.timeRange.start.seconds
            let end = start + group.timeRange.duration.seconds
            guard start.isFinite, end.isFinite else { continue }
            out.append(MusicChapter(title: title?.trimmingCharacters(in: .whitespaces).nilIfEmpty ?? "Song \(i + 1)",
                                    start: start, end: end))
        }
        return out
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
