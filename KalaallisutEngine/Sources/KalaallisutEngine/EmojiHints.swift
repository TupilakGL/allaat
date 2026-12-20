import Foundation

/// Emoji suggestions from how a word is built: a word starting with a known
/// stem ("nuannaar-" be happy) gets that stem's emoji (😊); with the negation
/// "-nngit-" inside it ("nuannaanngilaq" not happy) it gets the negated emoji
/// (😞) or none.
///
/// A hand-reviewed stem list rather than a sentiment model: no Greenlandic
/// sentiment data exists to train one, and Apple's NaturalLanguage sentiment
/// does not cover Kalaallisut. The prefixes were generated and checked with
/// the analyser itself (tools/sentiment/). Everything runs on the device.
public enum EmojiHints {
    private struct Stem {
        let prefixes: [String]
        let negatedPrefix: String?
        let emoji: String
        let negatedEmoji: String?
    }

    private static let index: (whole: [String: String], stems: [(prefix: String, stem: Stem)], negated: [(prefix: String, stem: Stem)]) = {
        var whole: [String: String] = [:]
        var stems: [(String, Stem)] = [], negated: [(String, Stem)] = []
        for line in EmojiHintData.table.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 5 else { continue }
            let s = Stem(prefixes: f[1].split(separator: ",").map(String.init),
                         negatedPrefix: f[2].isEmpty ? nil : f[2],
                         emoji: f[3], negatedEmoji: f[4].isEmpty ? nil : f[4])
            for p in s.prefixes {
                if p.hasPrefix("=") { whole[String(p.dropFirst())] = s.emoji } else { stems.append((p, s)) }
            }
            if let n = s.negatedPrefix { negated.append((n, s)) }
        }
        // Longest prefix first, so "nuannisaar" wins over a shorter overlap.
        stems.sort { $0.0.count > $1.0.count }
        negated.sort { $0.0.count > $1.0.count }
        return (whole, stems, negated)
    }()

    /// Whether `word` is on the list as a whole word — including words the
    /// analyser does not know (slang, names) that were added by hand. The
    /// keyboard treats those as real words: their emoji is offered and they
    /// are not "corrected".
    public static func isListedWord(_ word: String) -> Bool {
        index.whole[word.lowercased()] != nil
    }

    /// The emoji for a finished word, or nil.
    public static func emoji(for word: String) -> String? {
        let w = word.lowercased()               // sentence-start capitals
        guard w.count >= 3 else { return nil }
        if let e = index.whole[w] { return e }
        // A negated form whose stem changed shape: "nuannaanngilaq".
        if let n = index.negated.first(where: { w.hasPrefix($0.prefix) }) {
            return n.stem.negatedEmoji
        }
        guard let m = index.stems.first(where: { w.hasPrefix($0.prefix) }) else { return nil }
        // Negation further in: "nuannaarsinnaanngilaq" (cannot be happy).
        if w.dropFirst(m.prefix.count).contains("nngi") { return m.stem.negatedEmoji }
        return m.stem.emoji
    }
}
