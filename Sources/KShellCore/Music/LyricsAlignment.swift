import AVFoundation
import Foundation
import SoundAnalysis

/// Lines synced lyrics up with the song as this file has it.
///
/// LRCLIB's lyrics are timed to one cut of a song, and a music video often
/// isn't that cut: it opens with a longer intro (Loser's video runs 45 seconds
/// longer than the single, all of it before the first verse). LRCLIB has
/// entries carrying the video's length whose times are still the single's, so
/// matching on length lets them through, and every line came in early by the
/// whole difference. So the file is listened to — macOS's own sound
/// classifier, on this Mac, says where in it there's singing — and the lyrics
/// are moved to where they best fit it. A song they already fit is left alone.
enum LyricsAlignment {
    /// The classifier's verdicts are kept at this resolution, in seconds.
    static let step = 0.5
    /// How far lyrics may move: later for a longer intro, earlier for a
    /// shorter one.
    static let range: ClosedRange<Double> = -30...120

    /// How far to move `lyrics` (seconds, later is positive) to meet the
    /// singing in the file at `url`; 0 when they already fit or nothing can
    /// be told. Takes about a second for a four-minute song.
    static func shift(for lyrics: Lyrics, in url: URL) -> Double {
        guard lyrics.synced, let singing = singing(in: url) else { return 0 }
        return shift(for: lyrics, singing: singing)
    }

    /// How sure the classifier is that someone is singing, every `step`
    /// seconds through the file.
    static func singing(in url: URL) -> [Double]? {
        guard let request = try? SNClassifySoundRequest(classifierIdentifier: .version1),
              let analyzer = try? SNAudioFileAnalyzer(url: url) else { return nil }
        request.windowDuration = CMTime(seconds: 1, preferredTimescale: 48_000)
        request.overlapFactor = 0.5
        let listener = Listener()
        guard (try? analyzer.add(request, withObserver: listener)) != nil else { return nil }
        analyzer.analyze()
        guard !listener.heard.isEmpty, !listener.failed else { return nil }
        let end = listener.heard.map(\.at).max() ?? 0
        var curve = [Double](repeating: 0, count: Int(end / step) + 2)
        for (at, sure) in listener.heard {
            let i = Int(at / step)
            if curve.indices.contains(i) { curve[i] = max(curve[i], sure) }
        }
        return curve
    }

    /// The move that best lines the sung lines up with `singing`, the
    /// classifier's confidence every `step` seconds. Each line is taken as
    /// sung from its time for as long as its words take at the song's pace
    /// (to the next line at most), and the fit is the correlation between
    /// that and the singing, over the whole file — so a move is judged by the
    /// gaps it fills with words as well as the singing it covers. A move is
    /// only made when it is plainly better than none: a couple of seconds or
    /// more (closer is within what the classifier can tell), fitting clearly
    /// better, and fitting well.
    static func shift(for lyrics: Lyrics, singing: [Double]) -> Double {
        let lines = lyrics.lines.compactMap { line in line.time.map { ($0, line.text.count) } }
        guard lines.count >= 4, singing.count >= 20 else { return 0 }
        let pace = lyrics.pace
        let count = singing.count
        func sung(movedBy move: Double) -> [Double] {
            var mask = [Double](repeating: 0, count: count)
            for (k, (time, letters)) in lines.enumerated() where letters > 0 {
                let next = k + 1 < lines.count ? lines[k + 1].0 : time + 6
                let end = min(next, time + max(1.5, Double(letters) / pace) + 0.5) + move
                var i = max(0, Int(((time + move) / step).rounded()))
                while i < count, Double(i) * step < end {
                    mask[i] = 1
                    i += 1
                }
            }
            return mask
        }
        let none = correlation(sung(movedBy: 0), singing)
        var best = (move: 0.0, fit: none)
        var move = range.lowerBound
        while move <= range.upperBound {
            let fit = correlation(sung(movedBy: move), singing)
            if fit > best.fit { best = (move, fit) }
            move += step
        }
        guard abs(best.move) >= 2, best.fit - none >= 0.1, best.fit >= 0.3 else { return 0 }
        return best.move
    }

    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(min(a.count, b.count))
        guard n > 1 else { return 0 }
        let meanA = a.reduce(0, +) / n, meanB = b.reduce(0, +) / n
        var ab = 0.0, aa = 0.0, bb = 0.0
        for (x, y) in zip(a, b) {
            ab += (x - meanA) * (y - meanB)
            aa += (x - meanA) * (x - meanA)
            bb += (y - meanB) * (y - meanB)
        }
        return aa > 0 && bb > 0 ? ab / (aa * bb).squareRoot() : 0
    }

    /// Collects the classifier's verdicts on singing as it works through the
    /// file.
    private final class Listener: NSObject, SNResultsObserving {
        var heard: [(at: Double, sure: Double)] = []
        var failed = false

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            let middle = result.timeRange.start.seconds + result.timeRange.duration.seconds / 2
            heard.append((middle, result.classification(forIdentifier: "singing")?.confidence ?? 0))
        }

        func request(_ request: SNRequest, didFailWithError error: Error) { failed = true }
    }
}
