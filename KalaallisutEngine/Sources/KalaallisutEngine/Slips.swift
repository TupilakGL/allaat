import Foundation

/// Completion that forgives one slip of the finger in what has been typed so
/// far — the way Gboard's decoder treats each tap as "probably this key,
/// possibly a neighbour" (Ouyang et al. 2017) instead of taking it as exact.
///
/// Spelling suggestions (SpellCheck.swift) only start once typing pauses and
/// no real word fits at all. This works at every keystroke: the typed
/// letters with one likely slip undone are tried as prefixes too, and their
/// completions compete with the ordinary ones on the same ranking
/// (`costWeight × cost + lengthWeight × letters`) plus a penalty for the
/// assumed slip, so a word that fits what was typed exactly still wins.
/// Exact-prefix words from the frequency list are never displaced at all.
///
/// The slips: a neighbouring key (QWERTY), the Greenlandic sound slips e/i
/// and o/u, k/q (cheaper — the classic one), a doubled letter missed or
/// added (cheaper — length is the commonest Greenlandic slip), and two
/// neighbouring letters swapped.
extension Predictor {
    /// The penalty for one assumed slip, in ranking units (one letter of
    /// length is `lengthWeight`). Tuned with `slipeval`.
    public static let slipPenalty = 30

    public func completeForgiving(_ prefix: String, limit: Int, personal: PersonalLexicon?,
                                  penalty: Int = slipPenalty) -> [Suggestion] {
        let base = complete(prefix, limit: limit, personal: personal)
        let chars = Array(prefix)
        guard chars.count >= 3, chars.count <= 40, chars.allSatisfy({ $0.isLetter }) else { return base }

        // Learned words keep their place at the front, and so do words from
        // the frequency list that start exactly as typed: they are real,
        // ranked by use, and their morphology score (below) says nothing
        // about how common they are — scored on it, a slip guess like
        // "Berit" (for "Neri") jumped ahead of "Nerisassat".
        // (Learned words as shown — re-capitalised at a sentence start; the
        // lowercase spelling here once let "Nerivoq" switch this off.)
        let learned = Set(personal.map { Self.learnedCompletions(of: prefix, personal: $0) } ?? [])
        let front = base.prefix { learned.contains($0.word) || !$0.fromMorphology }
        var rest = base.dropFirst(front.count).map { ($0, rankScore($0.word)) }

        // Corrected prefixes that real words start with, cheapest slips first.
        var tried = Set<String>([prefix])
        var corrected: [(String, Int)] = []
        for (v, extra) in Self.slipVariants(chars, penalty: penalty) where !tried.contains(v) {
            tried.insert(v)
            if isPrefix(v) { corrected.append((v, extra)) }
        }
        corrected.sort { $0.1 < $1.1 }
        for (v, extra) in corrected.prefix(8) {
            for s in complete(v, limit: 2) {
                guard !front.contains(where: { $0.word == s.word }) else { continue }
                let score = rankScore(s.word) + extra
                if let i = rest.firstIndex(where: { $0.0.word == s.word }) {
                    if score < rest[i].1 { rest[i].1 = score }
                    continue
                }
                // In among the ordinary suggestions at its score, never
                // ahead of an equally good one.
                let at = rest.firstIndex { $0.1 > score } ?? rest.count
                rest.insert((s, score), at: at)
            }
        }
        return Array((Array(front) + rest.map(\.0)).prefix(limit))
    }

    /// The ranking score `complete` orders words by, for any word.
    func rankScore(_ word: String) -> Int {
        if let c = cost(of: word) { return c * Self.costWeight + word.utf8.count * Self.lengthWeight }
        let low = CaseFold.lowerFirst(word)
        if low != word, let c = cost(of: low) { return c * Self.costWeight + word.utf8.count * Self.lengthWeight }
        // a name reached by folding a lowercase spelling
        let up = CaseFold.upperFirst(word)
        if up != word, let c = cost(of: up) {
            return (c + Self.namePenalty) * Self.costWeight + word.utf8.count * Self.lengthWeight
        }
        return Int.max / 4
    }

    /// Whether any word starts with `s` (as typed, or with its first letter's
    /// case folded).
    func isPrefix(_ s: String) -> Bool {
        var st = KalDFA.State()
        if dfa.walk(s, scratch: &st) != nil { return true }
        let f = CaseFold.lowerFirst(s)
        if f != s, dfa.walk(f, scratch: &st) != nil { return true }
        let u = CaseFold.upperFirst(s)
        return u != s && dfa.walk(u, scratch: &st) != nil
    }

    /// Neighbouring keys on the letter plane (same row ±1, rows above and
    /// below where they overlap).
    static let neighbours: [Character: [Character]] = {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let indent: [Double] = [0, 0.5, 1.5]
        var pos: [Character: (Double, Int)] = [:]
        for (r, row) in rows.enumerated() { for (i, c) in row.enumerated() { pos[c] = (indent[r] + Double(i), r) } }
        var out: [Character: [Character]] = [:]
        for (c, (x, r)) in pos {
            out[c] = pos.filter { d, p in
                d != c && abs(p.1 - r) <= 1 && abs(p.0 - x) <= (p.1 == r ? 1.0 : 0.75)
            }.map(\.key)
        }
        return out
    }()

    /// Every one-slip correction of `chars`, with its penalty.
    static func slipVariants(_ chars: [Character], penalty: Int) -> [(String, Int)] {
        let cheap = penalty * 3 / 5
        var out: [(String, Int)] = []
        func add(_ cs: [Character], _ p: Int) { out.append((String(cs), p)) }
        for i in chars.indices {
            let c = chars[i], lower = Character(c.lowercased()), upper = c.isUppercase
            func cased(_ d: Character) -> Character { upper ? Character(d.uppercased()) : d }
            var subs: [(Character, Int)] = (neighbours[lower] ?? []).map { ($0, penalty) }
            switch lower {
            case "e": subs.append(("i", penalty))
            case "i": subs.append(("e", penalty))
            case "o": subs.append(("u", penalty))
            case "u": subs.append(("o", penalty))
            case "k": subs.append(("q", cheap))
            case "q": subs.append(("k", cheap))
            default: break
            }
            for (d, p) in subs { var v = chars; v[i] = cased(d); add(v, p) }
            // a doubled letter missed: double this one
            var dbl = chars; dbl.insert(c, at: i + 1); add(dbl, cheap)
            // a doubled letter added: undo the doubling
            if i > 0, chars[i - 1] == c { var v = chars; v.remove(at: i); add(v, cheap) }
            // two neighbours swapped
            if i + 1 < chars.count, chars[i + 1] != c { var v = chars; v.swapAt(i, i + 1); add(v, penalty) }
        }
        return out
    }
}
