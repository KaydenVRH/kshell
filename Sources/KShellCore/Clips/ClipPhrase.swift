import Foundation

/// The words that save a clip ("jarvis, clip that"), and whether a transcript
/// has just said them.
///
/// Speech recognition is close but never exact: it writes "Jarvis, clip that."
/// with punctuation and capitals, now and then hears a name one letter off
/// ("Jervis"), or runs the words on from whatever came before. So both sides
/// are cut into bare lowercase words, the phrase has to be the last thing
/// said, and a long word may be off by one letter. Short words ("clip",
/// "that") must be exact: one letter off them is another word.
public struct ClipPhrase: Equatable {
    public let words: [String]

    public init(_ phrase: String) {
        words = Self.words(in: phrase)
    }

    /// Whether `transcript` ends with the phrase. Only the end counts: the
    /// recogniser keeps rewriting the whole transcript as it listens, and the
    /// phrase said a minute ago is already done with.
    public func ends(_ transcript: String) -> Bool {
        guard !words.isEmpty else { return false }
        let heard = Self.words(in: transcript)
        guard heard.count >= words.count else { return false }
        return zip(heard.suffix(words.count), words).allSatisfy(Self.close)
    }

    /// Bare lowercase words, apostrophes kept ("that's").
    static func words(in text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
    }

    /// The same word, or a long one a letter off.
    static func close(_ heard: String, _ wanted: String) -> Bool {
        if heard == wanted { return true }
        guard wanted.count >= 5 else { return false }
        return distance(heard, wanted) <= 1
    }

    /// Levenshtein distance.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let current = row[j]
                row[j] = a[i - 1] == b[j - 1] ? previous : min(previous, row[j], row[j - 1]) + 1
                previous = current
            }
        }
        return row[b.count]
    }
}
