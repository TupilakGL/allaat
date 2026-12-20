import Foundation
import KalaallisutEngine

/// Everything the keyboard's engine says about a word, computed off the
/// main thread (the predictor is not built for concurrent use, so one actor
/// owns it).
struct FormInfo: Sendable, Hashable {
    let word: String
    let accepted: Bool
    let cost: Int?
    /// Letters typed before the keyboard first offers the word in its three
    /// suggestions; nil if never (typed in full).
    let suggestedAfter: Int?
    let emoji: String?
    var length: Int { word.count }
    /// Share of the word's letters the suggestion saves (tap replaces typing).
    var savedPercent: Int? {
        guard let k = suggestedAfter, length > 0 else { return nil }
        return Int((Double(length - k) / Double(length) * 100).rounded())
    }
}

struct TraceStep: Sendable, Hashable, Identifiable {
    var id: Int { prefix.count }
    let prefix: String
    let suggestions: [String]
    let rank: Int?          // position of the word among them, 1-based
}

struct Completion: Sendable, Hashable, Identifiable {
    var id: String { word }
    let rank: Int
    let word: String
    let cost: Int?
    let emoji: String?
}

actor Engine {
    private let predictor: Predictor
    let states: Int

    init() throws {
        let bg = FileManager.default.fileExists(atPath: Paths.bg.path) ? Paths.bg.path : nil
        predictor = try Predictor(dfaPath: Paths.dfa.path, freqPath: Paths.frq.path, bigramPath: bg)
        states = predictor.dfa.stateCount
    }

    func info(_ word: String) -> FormInfo {
        let ok = predictor.isValid(word)
        return FormInfo(word: word, accepted: ok, cost: predictor.cost(of: word),
                        suggestedAfter: ok ? predictor.lettersBeforeSuggested(word) : nil,
                        emoji: EmojiHints.emoji(for: word))
    }

    func trace(_ word: String) -> [TraceStep] {
        let chars = Array(word)
        guard chars.count >= 1 else { return [] }
        return (1...chars.count).map { k in
            let prefix = String(chars[..<k])
            let s = predictor.complete(prefix, limit: 3).map(\.word)
            return TraceStep(prefix: prefix, suggestions: s, rank: s.firstIndex(of: word).map { $0 + 1 })
        }
    }

    func completions(_ prefix: String, limit: Int) -> [Completion] {
        predictor.complete(prefix, limit: limit).enumerated().map { i, s in
            Completion(rank: i + 1, word: s.word, cost: predictor.cost(of: s.word), emoji: EmojiHints.emoji(for: s.word))
        }
    }

    func corrections(_ word: String) -> [String] {
        predictor.corrections(of: word, sentenceStart: false, limit: 8).map(\.word)
    }
}
