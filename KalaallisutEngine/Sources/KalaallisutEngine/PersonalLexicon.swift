import Foundation

/// Words this user types, learned on the device and used to rank their own
/// suggestions higher — the analyser knows which words are possible, not
/// which ones this person uses.
///
/// Privacy, by construction (App Review 4.4.1: a keyboard may "collect user
/// activity only to enhance the functionality of the user's keyboard
/// extension on the iOS device"):
///   - it stores single words with a score, never sentences or context;
///   - it lives in the keyboard's own storage and is never transmitted — the
///     extension has no network code at all;
///   - the caller decides what may be learned (not in sensitive fields, only
///     words the analyser accepts or the user picked), and the user can turn
///     learning off or erase everything from the app.
///
/// Scores fade with a 30-day half-life, so words the user stops typing sink
/// back and the store stays bounded (oldest-and-weakest evicted past capacity).
///
/// Words the analyser does not know (names, slang, colloquial forms like
/// "qanorippamita") are learned too, but held to a higher bar — typed three
/// times — so a one-off typo never becomes a suggestion; and replacing one
/// with a spelling correction forgets it.
public final class PersonalLexicon: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    private let capacity: Int

    /// word -> (score at `day`, `day` in days since the reference date,
    /// whether the analyser does not know the word)
    private var entries: [String: (score: Double, day: Double, unknown: Bool)] = [:]
    private var sorted: [String]?          // kept in order for prefix search
    /// Suggestions the user picked and at once deleted again, by lowercased
    /// word: (count at `day`, `day`), fading like the scores.
    private var undone: [String: (count: Double, day: Double)] = [:]
    private var unsaved = 0
    private static let saveQueue = DispatchQueue(label: "kukkuniiaat.lexicon.save", qos: .utility)

    public static let halfLifeDays = 30.0
    /// A word counts as "learned" — and is promoted — from this score on:
    /// typed twice, or picked once from the suggestion strip.
    public static let promoteAt = 1.5
    /// …and a word the analyser does not know, from here: typed three times.
    public static let promoteUnknownAt = 2.5

    public init(defaults: UserDefaults = .standard, key: String = "kukkuniiaat.lexicon",
                capacity: Int = 3000) {
        self.defaults = defaults
        self.key = key
        self.capacity = capacity
        if let raw = defaults.dictionary(forKey: key) as? [String: [Double]] {
            for (w, v) in raw where v.count >= 2 { entries[w] = (v[0], v[1], v.count > 2 && v[2] != 0) }
        }
        if let raw = defaults.dictionary(forKey: key + ".undone") as? [String: [Double]] {
            for (w, v) in raw where v.count == 2 { undone[w] = (v[0], v[1]) }
        }
    }

    public var count: Int { entries.count }

    private static func day(_ d: Date) -> Double { d.timeIntervalSinceReferenceDate / 86_400 }

    private func decayed(_ e: (score: Double, day: Double, unknown: Bool), at now: Double) -> Double {
        e.score * pow(0.5, max(now - e.day, 0) / Self.halfLifeDays)
    }

    /// The word's current score (0 if unknown).
    public func score(_ word: String, now: Date = Date()) -> Double {
        guard let e = entries[word] else { return 0 }
        return decayed(e, at: Self.day(now))
    }

    /// Records one use. `weight` 1 for a typed word, 2 for a picked suggestion.
    /// `unknown`: the analyser does not accept the word (a name, slang).
    public func learn(_ word: String, weight: Double = 1, unknown: Bool = false, now: Date = Date()) {
        guard !word.isEmpty, word.count <= 40 else { return }
        let t = Self.day(now)
        undone[word.lowercased()] = nil        // typed or picked on purpose: no longer unwanted
        let old = entries[word]
        let s = (old.map { decayed($0, at: t) } ?? 0) + weight
        // A word once confirmed by the analyser stays confirmed.
        entries[word] = (s, t, (old?.unknown ?? true) && unknown)
        if old == nil { insertSorted(word) }
        if entries.count > capacity { evict(at: t) }
        unsaved += 1
        if unsaved >= 10 { save() }
    }

    /// Keeps the prefix index current without re-sorting everything: a full
    /// sort after each new word cost the next keystroke several ms.
    private func insertSorted(_ w: String) {
        guard var keys = sorted else { return }            // built lazily on first use
        var lo = 0, hi = keys.count
        while lo < hi { let m = (lo + hi) / 2; if keys[m] < w { lo = m + 1 } else { hi = m } }
        keys.insert(w, at: lo)
        sorted = keys
    }

    /// Whether the user has typed this unknown word often enough to count it
    /// as theirs (so spell-check leaves it alone).
    public func knows(_ word: String, now: Date = Date()) -> Bool {
        guard let e = entries[word] else { return false }
        return decayed(e, at: Self.day(now)) >= (e.unknown ? Self.promoteUnknownAt : Self.promoteAt)
    }

    /// The user replaced this word with a correction: it was a typo, so an
    /// unknown word is forgotten. Words the analyser knows are kept.
    public func rejected(_ word: String) {
        guard let e = entries[word], e.unknown else { return }
        entries[word] = nil
        sorted?.removeAll { $0 == word }
        unsaved += 1
    }

    // MARK: - undone suggestions

    /// The user picked `word` from the suggestion strip and deleted it right
    /// away — the way Apple's keyboard learns that "if you reject the same
    /// suggestion a few times, iPhone stops suggesting it". Also takes back
    /// what picking it had taught (`learn(word, weight: 2)`).
    public func undoPick(_ word: String, now: Date = Date()) {
        let t = Self.day(now), k = word.lowercased()
        let n = undone[k].map { $0.count * pow(0.5, max(t - $0.day, 0) / Self.halfLifeDays) } ?? 0
        undone[k] = (n + 1, t)
        if let e = entries[word] {
            let left = decayed(e, at: t) - 2
            if left > 0.05 { entries[word] = (left, t, e.unknown) }
            else { entries[word] = nil; sorted?.removeAll { $0 == word } }
        }
        unsaved += 1
    }

    /// How many times `word` was picked and undone, fading with time:
    /// once moves it to the last slot, twice stops it being suggested.
    public func undoCount(_ word: String, now: Date = Date()) -> Double {
        guard let u = undone[word.lowercased()] else { return 0 }
        return u.count * pow(0.5, max(Self.day(now) - u.day, 0) / Self.halfLifeDays)
    }

    /// `suggestions` with undone ones moved last (once) or left out (twice).
    public func demoteUndone(_ suggestions: [Suggestion], now: Date = Date()) -> [Suggestion] {
        guard !undone.isEmpty else { return suggestions }
        var keep: [Suggestion] = [], last: [Suggestion] = []
        for s in suggestions {
            let n = undoCount(s.word, now: now)
            if n >= 1.5 { continue }
            if n >= 0.5 { last.append(s) } else { keep.append(s) }
        }
        return keep + last
    }

    /// Drops the weakest tenth, so eviction is rare rather than per word.
    private func evict(at t: Double) {
        let n = max(entries.count - capacity * 9 / 10, 1)
        let weakest = entries.map { ($0.key, decayed($0.value, at: t)) }
            .sorted { $0.1 < $1.1 }.prefix(n)
        for (w, _) in weakest { entries[w] = nil }
        sorted = nil
    }

    /// Learned words starting with `prefix` (longer than it), strongest first.
    public func completions(of prefix: String, now: Date = Date()) -> [(word: String, score: Double)] {
        guard !prefix.isEmpty else { return [] }
        if sorted == nil { sorted = entries.keys.sorted() }
        guard let keys = sorted else { return [] }
        // binary search for the first key >= prefix
        var lo = 0, hi = keys.count
        while lo < hi { let m = (lo + hi) / 2; if keys[m] < prefix { lo = m + 1 } else { hi = m } }
        let t = Self.day(now)
        var out: [(String, Double)] = []
        var i = lo
        while i < keys.count, keys[i].hasPrefix(prefix) {
            let w = keys[i]
            if w != prefix, let e = entries[w] {
                let s = decayed(e, at: t)
                if s >= (e.unknown ? Self.promoteUnknownAt : Self.promoteAt) { out.append((w, s)) }
            }
            i += 1
        }
        return out.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : ($0.0.count != $1.0.count ? $0.0.count < $1.0.count : $0.0 < $1.0) }
    }

    public func forgetAll() {
        entries.removeAll()
        undone.removeAll()
        sorted = nil
        unsaved = 0
        let defaults = self.defaults, key = self.key
        Self.saveQueue.async {                 // after any pending save
            defaults.removeObject(forKey: key)
            defaults.removeObject(forKey: key + ".undone")
        }
    }

    /// Writes in the background: serialising a few thousand words on the
    /// main thread every tenth word was a hitch in the middle of typing.
    public func save() {
        guard unsaved > 0 else { return }
        let snapshot = entries, undoneSnapshot = undone, defaults = self.defaults, key = self.key
        unsaved = 0
        Self.saveQueue.async {
            var raw: [String: [Double]] = [:]
            for (w, e) in snapshot { raw[w] = [e.score, e.day, e.unknown ? 1 : 0] }
            defaults.set(raw, forKey: key)
            var u: [String: [Double]] = [:]
            for (w, e) in undoneSnapshot { u[w] = [e.count, e.day] }
            defaults.set(u, forKey: key + ".undone")
        }
    }

    /// Blocks until pending background saves are written (tests, teardown).
    public func flush() { Self.saveQueue.sync {} }
}

extension Predictor {
    /// Completions of `prefix`, with the user's own learned words first.
    ///
    /// Learned words are promoted in their order of strength; the analyser's
    /// ranking fills the rest. Case works as in `complete`: a capitalised
    /// prefix (sentence start) also reaches learned lowercase words, shown
    /// re-capitalised.
    public func complete(_ prefix: String, limit: Int, personal: PersonalLexicon?) -> [Suggestion] {
        let base = complete(prefix, limit: limit)
        guard let personal, limit > 0 else { return base }
        let learned = Self.learnedCompletions(of: prefix, personal: personal)
        guard !learned.isEmpty else { return base }
        var out: [Suggestion] = []
        for w in learned where out.count < limit {
            let fromBase = base.first { $0.word == w }
            out.append(fromBase ?? Suggestion(word: w, frequency: 0, fromMorphology: true))
        }
        for s in base where out.count < limit && !out.contains(where: { $0.word == s.word }) {
            out.append(s)
        }
        return out
    }

    /// The user's learned words that complete `prefix`, as shown: a
    /// capitalised prefix (sentence start) also reaches learned lowercase
    /// words, re-capitalised ("Neri" → "Nerivoq" from "nerivoq").
    static func learnedCompletions(of prefix: String, personal: PersonalLexicon) -> [String] {
        let pbytes = Array(prefix.utf8)
        var learned = personal.completions(of: prefix).map(\.word)
        if CaseFold.isUpperFirst(pbytes),
           let v = CaseFold.variantFirst(pbytes, toLower: true) {
            let folded = String(decoding: v, as: UTF8.self)
            for w in personal.completions(of: folded).map(\.word) {
                let shown = String(decoding: CaseFold.recap(Array(w.utf8), to: pbytes), as: UTF8.self)
                if !learned.contains(shown) { learned.append(shown) }
            }
        }
        return learned
    }
}

extension Predictor {
    /// The spelling to learn for a word the user just finished or picked, or
    /// nil if it should not be learned at all.
    ///
    /// Only words the analyser accepts are learned, so typos never become
    /// suggestions. At a sentence start the capital is the keyboard's doing,
    /// so the lowercase form is learned when the analyser knows it; elsewhere
    /// a capital is the user's (a name) and is kept.
    public func learnableForm(_ word: String, sentenceStart: Bool) -> String? {
        guard word.count >= 2, word.count <= 40 else { return nil }
        let b = Array(word.utf8)
        if sentenceStart, CaseFold.isUpperFirst(b),
           let v = CaseFold.variantFirst(b, toLower: true) {
            let low = String(decoding: v, as: UTF8.self)
            if isValid(low) { return low }
        }
        return isValid(word) ? word : nil
    }

    /// The spelling to learn for a word the analyser does not know: lowercase
    /// at a sentence start (the capital is the keyboard's), as typed elsewhere.
    public func unknownForm(_ word: String, sentenceStart: Bool) -> String? {
        guard word.count >= 3, word.count <= 40, word.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" })
        else { return nil }
        let b = Array(word.utf8)
        if sentenceStart, CaseFold.isUpperFirst(b), let v = CaseFold.variantFirst(b, toLower: true) {
            return String(decoding: v, as: UTF8.self)
        }
        return word
    }
}
