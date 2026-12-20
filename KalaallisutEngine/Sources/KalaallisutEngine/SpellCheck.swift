import Foundation

/// Greenlandic spelling suggestions: the real words closest to something the
/// analyser does not accept ("angisuuvok" → "angisuuvoq").
///
/// A bounded edit-distance search run directly over the word automaton —
/// the same one that drives completion — so every suggestion is a word
/// Kukkuniiaat accepts. Edits are a wrong, missing or extra letter, or two
/// neighbouring letters swapped. A missing or extra *doubled* letter counts
/// half: vowel and consonant length (aa, rr, ll…) is the commonest Greenlandic
/// spelling slip, so "nuannarpunga" means "nuannaarpunga", not "nuannerpunga".
/// A wrong letter costs less when its key neighbours the right one (f/g) or
/// sounds alike in Greenlandic (e/i and o/u, written apart only before q and
/// r), and least for k/q — the classic Greenlandic slip — a case slip, or
/// æ/ø/å (the long-press letters) for a/o. A word from the frequency list
/// counts half an edit closer (with the AI ranking on, the v30 package's
/// 867,875-entry typo table — synthetic slips of those same words — needs no
/// shipping: this rule fixes 95.6% of its typos with valid targets first).
/// Among equally close words a frequency-list word wins, then the most
/// ordinary one (lowest morphological cost), then the one closest in length.
extension Predictor {
    /// `sentenceStart`: the capital (if any) is the keyboard's auto-capital,
    /// so the lowercase word is what counts. Mid-sentence a capital is the
    /// writer's (a name) and is searched as typed first.
    public func corrections(of word: String, sentenceStart: Bool = true, limit: Int = 3) -> [Suggestion] {
        let wbytes = Array(word.utf8)
        guard wbytes.count >= 2, wbytes.count < 60 else { return [] }
        if learnableForm(word, sentenceStart: sentenceStart) != nil { return [] }   // already a word
        var lower: [UInt8]? = nil
        if CaseFold.isUpperFirst(wbytes), let v = CaseFold.variantFirst(wbytes, toLower: true) { lower = v }
        var found: [[UInt8]] = [], recap: [UInt8]? = nil
        if sentenceStart, let l = lower {
            found = search(l, limit: limit + 2); recap = wbytes      // lowercase, shown capitalised
            if found.isEmpty { found = search(wbytes, limit: limit + 2); recap = nil }
        } else {
            found = search(wbytes, limit: limit + 2)
            if found.isEmpty, let l = lower { found = search(l, limit: limit + 2); recap = wbytes }
        }
        var out: [Suggestion] = []
        for w in found {
            let b = recap.map { CaseFold.recap(w, to: $0) } ?? w
            let s = String(decoding: b, as: UTF8.self)
            if s == word || out.contains(where: { $0.word == s }) { continue }
            out.append(Suggestion(word: s, frequency: 0, fromMorphology: true))
            if out.count == limit { break }
        }
        return out
    }

    /// Cost of typing symbol `a` where the word has `b`, in half-edits.
    private static func substitution(_ a: Int, _ b: Int, _ near: Set<Int>) -> Int {
        if a == b { return 0 }
        if near.contains(a << 8 | b) { return near.contains(1 << 20 | a << 8 | b) ? 1 : 2 }
        return 3
    }

    /// Neighbouring keys on the letter plane (same row ±1, rows above/below
    /// at the overlapping positions), as symbol-ID pairs; case slips and the
    /// long-press letters are tagged as closer still.
    private func nearKeys() -> Set<Int> {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let offsets: [Double] = [0, 0.5, 1.5]            // middle row indented, bottom after shift
        var pairs: [(String, String, Bool)] = []
        for (r, row) in rows.enumerated() {
            let chars = row.map(String.init)
            for (i, c) in chars.enumerated() {
                let x = Double(i) + offsets[r]
                for (r2, row2) in rows.enumerated() where abs(r2 - r) <= 1 {
                    for (j, d) in row2.map(String.init).enumerated() where d != c {
                        let x2 = Double(j) + offsets[r2]
                        if abs(x2 - x) <= (r2 == r ? 1.0 : 0.75) { pairs.append((c, d, false)) }
                    }
                }
                pairs.append((c, c.uppercased(), true))
            }
        }
        for (a, b) in [("a", "å"), ("a", "æ"), ("o", "ø"), ("k", "q")] {
            pairs.append((a, b, true)); pairs.append((a.uppercased(), b.uppercased(), true))
        }
        for (a, b) in [("e", "i"), ("o", "u")] {            // alike in sound
            pairs.append((a, b, false)); pairs.append((a.uppercased(), b.uppercased(), false))
        }
        var set = Set<Int>()
        for (a, b, close) in pairs {
            let ia = dfa.symbolIDs(Array(a.utf8)), ib = dfa.symbolIDs(Array(b.utf8))
            guard ia.count == 1, ib.count == 1, ia[0] >= 0, ib[0] >= 0 else { continue }
            for (x, y) in [(ia[0], ib[0]), (ib[0], ia[0])] {
                set.insert(x << 8 | y)
                if close { set.insert(1 << 20 | x << 8 | y) }
            }
        }
        return set
    }

    private struct Hit { var bytes: [UInt8]; var dist: Int; var cost: Int }

    private func search(_ bytes: [UInt8], limit: Int) -> [[UInt8]] {
        let q = dfa.symbolIDs(bytes)
        let n = q.count
        let near = nearKeys()
        guard n >= 2 else { return [] }
        // Distances are in half-edits: 2 per edit, 1 for a doubling slip.
        let k = (n <= 4 ? 1 : 2) * 2
        let maxDepth = n + k / 2
        var rows = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: maxDepth + 2)
        for i in 0...n { rows[0][i] = i * 2 }
        var states = [KalDFA.State](repeating: KalDFA.State(), count: maxDepth + 2)
        var copies = [KalDFA.Copy](repeating: KalDFA.Copy(), count: maxDepth + 2)
        var path: [UInt8] = []
        var syms = [Int](repeating: -1, count: maxDepth + 2)   // symbol taken at each depth
        var hits: [Hit] = []
        var visited = 0

        func consider(_ h: Hit) {
            if h.bytes == bytes { return }
            hits.append(h)
        }

        func visit(_ u: Int32, _ c: Int, _ d: Int, _ cost: Int) {
            visited += 1
            if visited > 60_000 { return }             // safety bound, never hit in practice
            dfa.load(state: u, into: &states[d])
            dfa.load(copy: c, of: states[d], into: &copies[d])
            if states[d].isFinal, d > 0, rows[d][n] <= k {
                consider(Hit(bytes: path, dist: rows[d][n], cost: cost + copies[d].finalWeight))
            }
            guard d < maxDepth else { return }
            for j in 0..<states[d].arcCount {
                let sym = Int(dfa.symbolID(states[d], j))
                // next DP row (optimal string alignment distance)
                rows[d + 1][0] = (d + 1) * 2
                var best = rows[d + 1][0]
                // the word has a letter the user left out; half if it doubles its neighbour
                let missing = (d > 0 && sym == syms[d]) ? 1 : 2
                for i in 1...n {
                    // the user typed a letter the word lacks; half if it doubles its neighbour
                    let extra = (i > 1 && q[i - 1] == q[i - 2]) ? 1 : 2
                    var v = min(rows[d][i - 1] + Self.substitution(q[i - 1], sym, near),
                                rows[d + 1][i - 1] + extra, rows[d][i] + missing)
                    if i > 1, d > 0, q[i - 1] == syms[d], q[i - 2] == sym {
                        v = min(v, rows[d - 1][i - 2] + 2)                 // swapped pair
                    }
                    rows[d + 1][i] = v
                    if v < best { best = v }
                }
                if best > k { continue }               // no completion can get back under k
                let t = states[d].targets[dfa.targetIndex(states[d], j)]
                syms[d + 1] = sym
                let sb = dfa.symbolBytes(UInt8(sym))
                path.append(contentsOf: sb)
                visit(t, Int(copies[d].targetCopies[j]), d + 1, cost + Int(copies[d].weights[j]))
                path.removeLast(sb.count)
                // `states[d]`/`copies[d]` are untouched by deeper levels
            }
        }
        visit(KalDFA.startState, 0, 0, 0)

        // A frequency-list word (one people actually write) counts half an
        // edit closer, and wins ties against words the morphology merely allows.
        func known(_ b: [UInt8]) -> UInt32 { freq.wordID(b).map { freq.frequency($0) } ?? 0 }
        let fr = hits.map { known($0.bytes) }
        let order = hits.indices.sorted {
            let a = hits[$0], b = hits[$1]
            let da = a.dist - (fr[$0] > 0 ? 1 : 0), db = b.dist - (fr[$1] > 0 ? 1 : 0)
            if da != db { return da < db }
            if (fr[$0] > 0) != (fr[$1] > 0) { return fr[$0] > 0 }
            if a.cost != b.cost { return a.cost < b.cost }
            let l0 = abs(a.bytes.count - bytes.count), l1 = abs(b.bytes.count - bytes.count)
            if l0 != l1 { return l0 < l1 }
            return a.bytes.lexicographicallyPrecedes(b.bytes)
        }
        hits = order.map { hits[$0] }
        // Only offer words about as close as the best one.
        guard let best = hits.first?.dist else { return [] }
        return hits.prefix { $0.dist <= best + 2 }.prefix(limit).map(\.bytes)
    }
}
