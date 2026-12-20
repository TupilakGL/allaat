import Foundation

/// The v30 package's small word-piece Transformer (neural_v28: 2 layers,
/// 48 wide, 192 BPE tokens, 61,248 weights), run directly in Swift — no
/// Core ML, nothing leaves the phone. It only scores words the engine
/// already suggests; it never adds one (every suggestion is still a word
/// Oqaasileriffik's analyser accepts).
///
/// File: `kal-neural.bin`, written by tools/aidata/build_neural.py.
/// AI-generated training data, unreviewed by native speakers, no licence:
/// test use only, behind the AI ranking switch.
public final class NeuralLM {
    public let vocab: [String]
    let dim, layers, heads, ff, ctx: Int
    private let merges: [(String, String)]
    private let tokenID: [String: Int]
    private let w: [Float]
    // weight offsets
    private let emb, pos: Int
    private struct Block { var n1w, n1b, qkvW, qkvB, projW, projB, n2w, n2b, f0W, f0B, f2W, f2B: Int }
    private let blocks: [Block]
    private let normW, normB, outW, outB: Int
    private var pieces: [String: [Int]] = [:]

    static let bos = 1, unk = 3, space = 4

    public init(path: String) throws {
        let d = try Data(contentsOf: URL(fileURLWithPath: path))
        guard d.count > 36, d.prefix(6) == Data("KALNN1".utf8) else { throw EngineError.malformed("kal-neural.bin magic") }
        let bytes = [UInt8](d)
        func u32(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o+1]) << 8 | Int(bytes[o+2]) << 16 | Int(bytes[o+3]) << 24 }
        let nv = u32(8); dim = u32(12); layers = u32(16); heads = u32(20); ff = u32(24); ctx = u32(28)
        let nm = u32(32)
        var o = 36
        func str() -> String {
            let n = Int(bytes[o]); defer { o += 1 + n }
            return String(decoding: bytes[(o + 1)..<(o + 1 + n)], as: UTF8.self)
        }
        vocab = (0..<nv).map { _ in str() }
        merges = (0..<nm).map { _ in (str(), str()) }
        while o % 4 != 0 { o += 1 }
        var ids: [String: Int] = [:]
        for (i, v) in vocab.enumerated() where i > 4 { ids[v] = i }
        tokenID = ids

        let count = (bytes.count - o) / 4
        var ws = [Float](repeating: 0, count: count)
        ws.withUnsafeMutableBytes { dst in
            bytes.withUnsafeBytes { src in dst.copyMemory(from: UnsafeRawBufferPointer(rebasing: src[o..<(o + count * 4)])) }
        }
        w = ws
        var at = 0
        func take(_ n: Int) -> Int { defer { at += n }; return at }
        emb = take(nv * dim); pos = take(ctx * dim)
        var bs: [Block] = []
        for _ in 0..<layers {
            bs.append(Block(n1w: take(dim), n1b: take(dim), qkvW: take(3 * dim * dim), qkvB: take(3 * dim),
                            projW: take(dim * dim), projB: take(dim), n2w: take(dim), n2b: take(dim),
                            f0W: take(ff * dim), f0B: take(ff), f2W: take(dim * ff), f2B: take(dim)))
        }
        blocks = bs
        normW = take(dim); normB = take(dim); outW = take(nv * dim); outB = take(nv)
        guard at == count else { throw EngineError.malformed("kal-neural.bin: \(count) weights, expected \(at)") }
    }

    // MARK: - tokens

    /// Word pieces of one lowercase word (letters only); unknown letters → <unk>.
    public func tokens(of word: String) -> [Int] {
        if let t = pieces[word] { return t }
        var parts = word.map { String($0) }
        for (a, b) in merges where parts.count > 1 {
            var i = 0
            var out: [String] = []
            out.reserveCapacity(parts.count)
            while i < parts.count {
                if i + 1 < parts.count, parts[i] == a, parts[i + 1] == b { out.append(a + b); i += 2 }
                else { out.append(parts[i]); i += 1 }
            }
            parts = out
        }
        let t = parts.map { tokenID[$0] ?? Self.unk }
        if pieces.count < 4096 { pieces[word] = t }
        return t
    }

    /// NFC lowercase letter runs, as the model was trained.
    public static func words(_ text: String) -> [String] {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    // MARK: - forward pass (one token at a time, keys/values cached)

    public struct State {
        fileprivate var k: [[Float]], v: [[Float]]   // per layer, t × dim
        public fileprivate(set) var length = 0
        fileprivate var last: [Float] = []           // final hidden state of the last token
    }

    public func start() -> State { State(k: Array(repeating: [], count: layers), v: Array(repeating: [], count: layers)) }

    private func layerNorm(_ x: [Float], _ g: Int, _ b: Int) -> [Float] {
        var mean: Float = 0; for v in x { mean += v }; mean /= Float(dim)
        var vr: Float = 0; for v in x { vr += (v - mean) * (v - mean) }; vr /= Float(dim)
        let inv = 1 / (vr + 1e-5).squareRoot()
        return (0..<dim).map { (x[$0] - mean) * inv * w[g + $0] + w[b + $0] }
    }

    private func linear(_ x: [Float], _ W: Int, _ B: Int, out n: Int) -> [Float] {
        let m = x.count
        var y = [Float](repeating: 0, count: n)
        w.withUnsafeBufferPointer { wp in
            x.withUnsafeBufferPointer { xp in
                for r in 0..<n {
                    var s = wp[B + r]
                    let row = W + r * m
                    for c in 0..<m { s += wp[row + c] * xp[c] }
                    y[r] = s
                }
            }
        }
        return y
    }

    /// Feeds one token; returns false once the context window is full.
    @discardableResult
    public func feed(_ token: Int, _ s: inout State) -> Bool {
        guard s.length < ctx else { return false }
        let t = s.length
        var x = (0..<dim).map { w[emb + token * dim + $0] + w[pos + t * dim + $0] }
        let hd = dim / heads, scale = 1 / Float(hd).squareRoot()
        for (l, b) in blocks.enumerated() {
            let h = layerNorm(x, b.n1w, b.n1b)
            let qkv = linear(h, b.qkvW, b.qkvB, out: 3 * dim)
            s.k[l].append(contentsOf: qkv[dim..<(2 * dim)])
            s.v[l].append(contentsOf: qkv[(2 * dim)..<(3 * dim)])
            var att = [Float](repeating: 0, count: dim)
            let T = t + 1
            var sc = [Float](repeating: 0, count: T)
            for hh in 0..<heads {
                let q0 = hh * hd
                var mx = -Float.infinity
                for j in 0..<T {
                    var d: Float = 0
                    for e in 0..<hd { d += qkv[q0 + e] * s.k[l][j * dim + q0 + e] }
                    sc[j] = d * scale; mx = max(mx, sc[j])
                }
                var sum: Float = 0
                for j in 0..<T { sc[j] = expf(sc[j] - mx); sum += sc[j] }
                for j in 0..<T {
                    let p = sc[j] / sum
                    for e in 0..<hd { att[q0 + e] += p * s.v[l][j * dim + q0 + e] }
                }
            }
            let pr = linear(att, b.projW, b.projB, out: dim)
            for i in 0..<dim { x[i] += pr[i] }
            let h2 = layerNorm(x, b.n2w, b.n2b)
            var f = linear(h2, b.f0W, b.f0B, out: ff)
            for i in 0..<ff { f[i] = 0.5 * f[i] * (1 + erff(f[i] / 2.0.squareRoot().float)) }
            let f2 = linear(f, b.f2W, b.f2B, out: dim)
            for i in 0..<dim { x[i] += f2[i] }
        }
        s.last = x
        s.length += 1
        return true
    }

    /// Logits for the token after the last one fed.
    public func logits(_ s: State) -> [Float] {
        linear(layerNorm(s.last, normW, normB), outW, outB, out: vocab.count)
    }

    private func logSoftmax(_ z: [Float], _ i: Int) -> Float {
        let mx = z.max() ?? 0
        var sum: Float = 0
        for v in z { sum += expf(v - mx) }
        return z[i] - mx - logf(sum)
    }

    // MARK: - scoring

    /// The state after `context` (earlier words of the sentence), ready for
    /// the next word: <bos> w1 <space> w2 … <space>. Keeps the last words
    /// that fit, leaving room for a candidate.
    public func prime(context: [String]) -> State {
        var toks: [Int] = []
        for word in context { toks += tokens(of: word); toks.append(Self.space) }
        let room = ctx - 1 - 24
        if toks.count > room { toks = Array(toks.suffix(room)) }
        var s = start()
        feed(Self.bos, &s)
        for t in toks { feed(t, &s) }
        return s
    }

    /// Mean log-probability per letter of `word` followed by a space, after
    /// `primed`; nil for a word with letters the model does not know.
    public func score(_ word: String, after primed: State) -> Float? {
        let t = tokens(of: word) + [Self.space]
        if t.contains(Self.unk) { return nil }
        var s = primed
        var total: Float = 0
        for tok in t {
            guard s.length < ctx else { return nil }
            total += logSoftmax(logits(s), tok)
            feed(tok, &s)
        }
        return total / Float(word.count + 1)
    }
}

private extension Double { var float: Float { Float(self) } }
