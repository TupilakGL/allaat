import Foundation

/// A predicted word.
public struct Suggestion: Sendable, Equatable {
    public let word: String
    public let frequency: UInt32
    /// True when the word came from the automaton rather than the corpus —
    /// a form no corpus contains, which in a polysynthetic language is common.
    public let fromMorphology: Bool
    /// An emoji offered for the word just typed (see EmojiHints) rather than
    /// a completion of it.
    public var isEmoji: Bool = false
    /// A spelling correction for the word *before* the cursor (the user has
    /// already typed the space); picking it replaces that word.
    public var replacesPrevious: Bool = false
    /// Not a word: the "Passwords" button offered in login fields. Only the
    /// system keyboard can offer Password AutoFill, so it switches to the
    /// next keyboard (normally the system one), where AutoFill waits.
    public var opensPasswords: Bool = false

    /// The "Passwords" button (see `opensPasswords`).
    public static let passwords: Suggestion = {
        var s = Suggestion(word: "Passwords", frequency: 0, fromMorphology: false)
        s.opensPasswords = true
        return s
    }()

    /// An emoji suggestion.
    public init(emoji: String) {
        word = emoji; frequency = 0; fromMorphology = false; isEmoji = true
    }
    init(word: String, frequency: UInt32, fromMorphology: Bool) {
        self.word = word; self.frequency = frequency; self.fromMorphology = fromMorphology
    }
    /// A word read from a swipe (see `decodeSwipe`), offered in the strip.
    public init(swiped word: String) {
        self.init(word: word, frequency: 0, fromMorphology: true)
    }
}

/// Greenlandic word prediction.
///
/// Three data sources, in order: corpus frequency covers what people actually
/// type; the automaton covers the infinite agglutinative tail no corpus can;
/// bigrams predict the next word once one is finished. Every lookup is also
/// run with the first character case-folded, because the keyboard
/// auto-capitalises sentence starts while the corpus stores common words
/// lowercase — without the fold, the first word of every sentence gets no
/// predictions.
///
/// This mirrors `tools/kalpredict.h` exactly; `make swift` diffs the two.
public final class Predictor: @unchecked Sendable {
    public let dfa: KalDFA
    public let freq: KalFreq
    public let bigram: KalBigram?
    /// Optional small Transformer (AI ranking test only): re-orders next-word
    /// suggestions by the sentence so far. Never used while a word is typed —
    /// it made completions worse there (tools/aidata/build_neural.py).
    public var neural: NeuralLM?

    private var scratch = KalDFA.State()
    private var copyScratch = KalDFA.Copy()
    private var heap: [Node] = []

    /// Ranking: by `costWeight × cost + lengthWeight × letters`, so one unit
    /// of morphological cost weighs as much as costWeight/lengthWeight
    /// letters. Pure cost order (length only breaking ties) let long rare
    /// stems fill all three slots, and common forms like "illut" (plural) and
    /// "illumi" (in the house) were never offered. Tuned on 21,246 everyday
    /// forms of 2,000 stems (tools/evalpred.c). Costs are in half units
    /// (tools/morphcost.h). Identical to kal_rank_w / kal_rank_l / kal_rank_p
    /// in kaldfa.h; costWeight 0 restores pure cost order.
    public static let costWeight = 5
    public static let lengthWeight = 6
    /// Half units a name pays when reached by case folding (typing "illu"
    /// should not offer the name "Illum" before "illut").
    public static let namePenalty = 4

    /// Search limits, identical to `KAL_WCAP` / `KAL_WMAXEXTRA` in kaldfa.h.
    private static let searchCap = 20_000
    private static let maxExtraLimit = 36

    /// A search node: the completion so far, its cost, and where it stands.
    /// `emit` marks a finished word waiting to be reported.
    private struct Node {
        var cost: Int
        var bytes: [UInt8]
        var emit: Bool
        var state: Int32
        var copy: Int
    }

    public init(dfaPath: String, freqPath: String, bigramPath: String? = nil) throws {
        self.dfa = try KalDFA(path: dfaPath)
        self.freq = try KalFreq(path: freqPath)
        self.bigram = try bigramPath.map { try KalBigram(path: $0) }
        self.heap.reserveCapacity(Self.searchCap + 64)
    }

    /// Is this a well-formed Greenlandic word?
    public func isValid(_ word: String) -> Bool { dfa.accepts(word) }

    // MARK: - completion

    public func complete(_ prefix: String, limit: Int = 8, maxExtraBytes: Int = 7) -> [Suggestion] {
        let pbytes = Array(prefix.utf8)
        guard !pbytes.isEmpty, pbytes.count < 90 else { return [] }
        let upper = CaseFold.isUpperFirst(pbytes)
        let variant = CaseFold.variantFirst(pbytes, toLower: upper)

        // Top-`limit` display forms, deduped: the same word can arrive from
        // both the as-typed and the folded scan. Order: frequency desc, then
        // length asc, then bytes asc — identical to the C reference.
        var top: [(w: [UInt8], c: UInt32)] = []
        func better(_ x: (w: [UInt8], c: UInt32), _ y: (w: [UInt8], c: UInt32)) -> Bool {
            if x.c != y.c { return x.c > y.c }
            if x.w.count != y.w.count { return x.w.count < y.w.count }
            for i in 0..<x.w.count where x.w[i] != y.w[i] { return x.w[i] < y.w[i] }
            return false
        }
        func insert(_ c: (w: [UInt8], c: UInt32)) {
            if let i = top.firstIndex(where: { $0.w == c.w }) {
                if c.c <= top[i].c { return }
                top.remove(at: i)
            }
            if top.count == limit && !better(c, top[top.count - 1]) { return }
            if top.count < limit { top.append(c) } else { top[top.count - 1] = c }
            var pos = top.count - 1
            while pos > 0 && better(top[pos], top[pos - 1]) { top.swapAt(pos, pos - 1); pos -= 1 }
        }
        func scanCorpus(_ p: [UInt8], recapTo: [UInt8]?) {
            for i in freq.range(prefix: p) {
                let L = freq.wordLength(i)
                if L == p.count || L >= 96 { continue }     // the prefix itself
                // Reject on frequency and length before allocating anything:
                // for a one-letter prefix the range holds thousands of words,
                // nearly all of which lose to the current top `limit` here.
                // Only ties that could still win fall through to the full,
                // byte-level comparison below, so the result is unchanged.
                if top.count == limit, let last = top.last {
                    let c = freq.frequency(i)
                    if c < last.c || (c == last.c && L > last.w.count) { continue }
                }
                var w = Array(freq.wordBytes(i))
                if let r = recapTo { w = CaseFold.recap(w, to: r) }
                insert((w, freq.frequency(i)))
            }
        }
        scanCorpus(pbytes, recapTo: nil)
        if let v = variant {
            // Folded scan; when the user typed a capital, show its hits
            // capitalised to match.
            scanCorpus(v, recapTo: upper ? pbytes : nil)
        }
        var out = top.map {
            Suggestion(word: String(decoding: $0.w, as: UTF8.self),
                       frequency: $0.c, fromMorphology: false)
        }
        if out.count >= limit { return out }

        // Morphology, ranked by how each word is built. The as-typed and the
        // case-folded searches are merged on total cost (prefix + completion).
        // Folding lets a capitalised prefix reach lowercase words (shown
        // re-capitalised) and a lowercase one reach proper nouns ("nuum" ->
        // Nuummi). At equal cost the word found from a lowercase spelling
        // wins: the keyboard capitalises sentence starts itself, so "Angut"
        // is far more often "angut" than a name.
        let want = min(limit, 64)
        var found = morphological(prefixBytes: pbytes, recapTo: nil, proper: upper,
                                  limit: want, maxExtraBytes: maxExtraBytes)
        if let v = variant {
            found += morphological(prefixBytes: v, recapTo: upper ? pbytes : nil, proper: !upper,
                                   limit: want, maxExtraBytes: maxExtraBytes)
        }
        func morphBetter(_ x: MorphHit, _ y: MorphHit) -> Bool {
            if Self.costWeight > 0 {
                // a name reached from a lowercase spelling pays namePenalty cost units
                let sx = (x.cost + (x.proper ? Self.namePenalty : 0)) * Self.costWeight + x.word.count * Self.lengthWeight
                let sy = (y.cost + (y.proper ? Self.namePenalty : 0)) * Self.costWeight + y.word.count * Self.lengthWeight
                if sx != sy { return sx < sy }
            }
            if x.cost != y.cost { return x.cost < y.cost }
            if x.proper != y.proper { return !x.proper }
            if x.word.count != y.word.count { return x.word.count < y.word.count }
            for i in 0..<x.word.count where x.word[i] != y.word[i] { return x.word[i] < y.word[i] }
            return false
        }
        // stable insertion sort, as in kalpredict.h
        if found.count > 1 {
            for i in 1..<found.count {
                let x = found[i]; var j = i
                while j > 0 && morphBetter(x, found[j - 1]) { found[j] = found[j - 1]; j -= 1 }
                found[j] = x
            }
        }
        for h in found where out.count < limit {
            let s = String(decoding: h.word, as: UTF8.self)
            if out.contains(where: { $0.word == s }) { continue }
            out.append(Suggestion(word: s, frequency: 0, fromMorphology: true))
        }
        return out
    }

    // MARK: - next word

    /// Continuations of a finished word, from corpus bigrams. Falls back to
    /// the case-folded form when the as-typed form has none.
    /// `sentence`: the words of the sentence so far (ending with `word`);
    /// with the neural model loaded, the corpus continuations are re-ordered
    /// by it. On held-out sentences this put the right word first 28.8% of
    /// the time against 23.4% (top 3: 46.8% against 44.1%).
    public func nextWords(after word: String, limit: Int = 8, sentence: [String]) -> [Suggestion] {
        guard let neural, !sentence.isEmpty else { return nextWords(after: word, limit: limit) }
        let c = nextWords(after: word, limit: max(limit, 8))
        guard c.count > 1 else { return c }
        let primed = neural.prime(context: sentence)
        let sc = c.map { neural.score($0.word.lowercased(), after: primed) ?? -.infinity }
        return c.indices.sorted { sc[$0] != sc[$1] ? sc[$0] > sc[$1] : $0 < $1 }.prefix(limit).map { c[$0] }
    }

    public func nextWords(after word: String, limit: Int = 8) -> [Suggestion] {
        guard let bigram else { return [] }
        let wbytes = Array(word.utf8)
        guard !wbytes.isEmpty, wbytes.count < 96 else { return [] }
        var out: [Suggestion] = []
        for attempt in 0..<2 where out.isEmpty {
            var q = wbytes
            if attempt == 1 {
                guard let v = CaseFold.variantFirst(wbytes, toLower: CaseFold.isUpperFirst(wbytes))
                else { break }
                q = v
            }
            guard let id = freq.wordID(q) else { continue }
            for (r, c) in bigram.pairs(after: UInt32(id)) {
                if out.count >= limit { break }
                if freq.wordLength(Int(r)) >= 96 { continue }
                out.append(Suggestion(word: freq.word(Int(r)), frequency: c, fromMorphology: false))
            }
        }
        return out
    }

    // MARK: - morphology

    private struct MorphHit {
        var word: [UInt8]
        var cost: Int
        var proper: Bool
    }

    @inline(__always)
    private static func score(_ cost: Int, _ len: Int) -> Int {
        costWeight > 0 ? cost * costWeight + len * lengthWeight : cost
    }

    @inline(__always)
    private static func less(_ a: Node, _ b: Node) -> Bool {
        let sa = score(a.cost, a.bytes.count), sb = score(b.cost, b.bytes.count)
        if sa != sb { return sa < sb }
        if a.cost != b.cost { return a.cost < b.cost }
        if a.bytes.count != b.bytes.count { return a.bytes.count < b.bytes.count }
        for i in 0..<a.bytes.count where a.bytes[i] != b.bytes[i] { return a.bytes[i] < b.bytes[i] }
        return a.emit && !b.emit
    }
    private func push(_ x: Node) {
        heap.append(x)
        var i = heap.count - 1
        while i > 0 {
            let p = (i - 1) / 2
            if !Self.less(heap[i], heap[p]) { break }
            heap.swapAt(i, p); i = p
        }
    }
    private func pop() -> Node {
        let r = heap[0]
        let last = heap.removeLast()
        if !heap.isEmpty {
            heap[0] = last
            var i = 0
            while true {
                let l = 2 * i + 1
                var m = i
                if l < heap.count && Self.less(heap[l], heap[m]) { m = l }
                if l + 1 < heap.count && Self.less(heap[l + 1], heap[m]) { m = l + 1 }
                if m == i { break }
                heap.swapAt(m, i); i = m
            }
        }
        return r
    }

    /// Best-first completion by morphological cost: cheapest first, then
    /// shorter, then bytewise. That is a total order — each node is a distinct
    /// string, and a word's emission sorts before its expansion — so this pops
    /// exactly the sequence `kal_wcomplete` in kaldfa.h does.
    ///
    /// Pruned by `distanceToFinal`: a branch is entered only when it can still
    /// finish inside the byte budget. Costs are *total*: the prefix's own plus
    /// the completion's.
    private func morphological(prefixBytes: [UInt8], recapTo: [UInt8]?, proper: Bool,
                               limit: Int, maxExtraBytes: Int) -> [MorphHit] {
        guard limit > 0,
              let (start, prefixCost) = dfa.weightedWalk(prefixBytes, scratch: &scratch, copy: &copyScratch)
        else { return [] }
        let maxExtra = min(maxExtraBytes, Self.maxExtraLimit)
        heap.removeAll(keepingCapacity: true)
        push(Node(cost: 0, bytes: [], emit: false, state: start.state, copy: start.copy))

        var found: [MorphHit] = []
        var pops = 0
        var st = KalDFA.State()
        var cp = KalDFA.Copy()

        while !heap.isEmpty && found.count < limit {
            if pops >= Self.searchCap { break }
            pops += 1
            let x = pop()
            if x.emit {
                var w = prefixBytes + x.bytes
                if let r = recapTo { w = CaseFold.recap(w, to: r) }
                found.append(MorphHit(word: w, cost: prefixCost + x.cost, proper: proper))
                continue
            }
            dfa.load(state: x.state, into: &st)
            dfa.load(copy: x.copy, of: st, into: &cp)
            if st.isFinal && !x.bytes.isEmpty && heap.count < Self.searchCap {
                var e = x; e.cost += cp.finalWeight; e.emit = true
                push(e)
            }
            for j in 0..<st.arcCount {
                let sym = dfa.symbolID(st, j)
                let sb = dfa.symbolBytes(sym)
                let newLen = x.bytes.count + sb.count
                if newLen > maxExtra { continue }
                let tgt = st.targets[dfa.targetIndex(st, j)]
                let d = dfa.distanceToFinal(tgt)
                if d == 255 || newLen + d > maxExtra { continue }   // cannot finish in budget
                if heap.count >= Self.searchCap { continue }
                var next = x.bytes
                next.append(contentsOf: sb)
                push(Node(cost: x.cost + Int(cp.weights[j]), bytes: next, emit: false,
                          state: tgt, copy: Int(cp.targetCopies[j])))
            }
        }
        return found
    }
}
