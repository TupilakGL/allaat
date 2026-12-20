import Foundation

/// A point on the keyboard, in key units: x in key widths, y in key rows.
/// Measuring both axes in keys makes every key a unit square, so a slip of a
/// quarter key costs the same sideways as up or down.
public struct SwipePoint: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// Where the letter keys sit, in key units.
public struct SwipeKeys: Sendable {
    public var centers: [Character: SwipePoint]
    public init(centers: [Character: SwipePoint]) { self.centers = centers }

    /// The QWERTY letter plane the keyboard uses: middle row indented half a
    /// key, bottom row one and a half (after shift).
    public static let standard: SwipeKeys = {
        var c: [Character: SwipePoint] = [:]
        for (r, (row, indent)) in [("qwertyuiop", 0.0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)].enumerated() {
            for (i, ch) in row.enumerated() { c[ch] = SwipePoint(indent + Double(i) + 0.5, Double(r) + 0.5) }
        }
        return SwipeKeys(centers: c)
    }()
}

/// The decoder's knobs, tuned with `swipeeval` on generated paths.
public struct SwipeTuning: Sendable {
    /// Typical distance (keys) between where a finger passes and a key's centre.
    public var sigma = 0.5
    /// A key counts as passed when the path comes this close (keys).
    public var radius = 0.85
    /// Weight of the path straying from the straight line between two letters.
    public var shapeWeight = 1.0
    /// Weight of path the word leaves unexplained: length beyond the straight
    /// line between two consecutive letters (a skipped zig-zag along a row
    /// stays near the line but is much longer than it).
    public var detourWeight = 2.0
    /// Weight of the word's morphological cost (half units), against the path.
    public var morphWeight = 1.5
    /// Cost of reading a doubled letter (aa, ll) into a single pass.
    public var doublePenalty = 0.3
    /// Cost of a letter placed where the path runs straight on (a finger
    /// turns, or at least bends, at the letters it means); nothing at a
    /// reversal.
    public var straightPenalty = 0.0
    /// A partial word whose letters reach a point of the path this much worse
    /// than the best partial word seen there is dropped (a beam: not exact,
    /// but hopeless branches are most of the search).
    public var beam = 12.0
    /// Path resampling step (keys).
    public var step = 0.2
    /// Cost of a capital letter (names: Nuuk, Sisimiut), so that an ordinary
    /// word wins when both fit the path.
    public var capitalPenalty = 3.0
    /// Search budget in automaton states.
    public var budget = 150_000
    public init() {}
}

public struct SwipeCandidate: Sendable {
    public var word: String
    public var score: Double
    public var morphCost: Int
}

extension Predictor {
    /// Words the swipe `path` (in key units, see `SwipeKeys`) most likely
    /// spells, best first.
    ///
    /// The search walks the word automaton — every candidate is a word the
    /// analyser accepts — placing each letter of a word on a point where the
    /// path passes its key, in order: the first letter at the start of the
    /// path, the last at its end. A doubled letter shares its twin's point,
    /// since a swipe cannot show length (aa, ll, qq), which Greenlandic
    /// writes everywhere. A word scores by how far its keys lie from their
    /// points, how far the path strays from the straight line between
    /// consecutive letters (so a corner the word does not explain costs), and
    /// how it is built (the same morphological cost that ranks completions).
    public func decodeSwipe(_ path: [SwipePoint], keys: SwipeKeys = .standard,
                            limit: Int = 3, tuning: SwipeTuning = SwipeTuning()) -> [SwipeCandidate] {
        decodeSwipeWithStats(path, keys: keys, limit: limit, tuning: tuning).candidates
    }

    /// `only`: score just this word (for evaluating the decoder).
    public func decodeSwipeWithStats(_ raw: [SwipePoint], keys: SwipeKeys = .standard, limit: Int = 3,
                                     tuning t: SwipeTuning = SwipeTuning(), only: String? = nil)
        -> (candidates: [SwipeCandidate], visited: Int) {
        let onlyBytes = only.map { Array($0.utf8) }
        let p = Self.resample(raw, step: t.step)
        let n = p.count
        guard n >= 2 else { return ([], 0) }

        // Letter keys by automaton symbol; a capital rides on its letter's key.
        var keyOf = [Int](repeating: -1, count: 256)
        var capital = [Bool](repeating: false, count: 256)
        var centers: [SwipePoint] = []
        for (ch, c) in keys.centers {
            let ids = dfa.symbolIDs(Array(String(ch).utf8))
            guard ids.count == 1, ids[0] >= 0 else { continue }
            keyOf[ids[0]] = centers.count
            let up = dfa.symbolIDs(Array(String(ch).uppercased().utf8))
            if up.count == 1, up[0] >= 0, up[0] != ids[0] {
                keyOf[up[0]] = centers.count
                capital[up[0]] = true
            }
            centers.append(c)
        }
        let s2 = t.sigma * t.sigma
        func d2(_ a: SwipePoint, _ b: SwipePoint) -> Double {
            let dx = a.x - b.x, dy = a.y - b.y; return dx * dx + dy * dy
        }
        // How straight the path runs through each point: 1 straight on, 0 at
        // a reversal (directions over ±w points).
        let w = max(Int(0.3 / t.step), 1)
        var straight = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let a = p[max(i - w, 0)], b = p[i], c = p[min(i + w, n - 1)]
            let ux = b.x - a.x, uy = b.y - a.y, vx = c.x - b.x, vy = c.y - b.y
            let nu = (ux * ux + uy * uy).squareRoot(), nv = (vx * vx + vy * vy).squareRoot()
            straight[i] = nu > 0 && nv > 0 ? max((ux * vx + uy * vy) / (nu * nv), 0) : 0
        }
        // Where the path passes each key: every point where it comes closest
        // (a local minimum of distance), not one per pass — a path swinging
        // between neighbouring keys (s-a-s-a, e-r-e-r) never leaves either.
        let r2 = t.radius * t.radius
        var passes = [[(i: Int, cost: Double)]](repeating: [], count: centers.count)
        var startCost = [Double](repeating: .infinity, count: centers.count)
        for (k, c) in centers.enumerated() {
            var dist = [Double](repeating: 0, count: n)
            for i in 0..<n { dist[i] = d2(p[i], c) }
            var i = 0
            while i < n {
                guard dist[i] <= r2 else { i += 1; continue }
                // a plateau counts once, at its middle
                var j = i
                while j + 1 < n, dist[j + 1] == dist[i] { j += 1 }
                let left = i == 0 || dist[i - 1] > dist[i]
                let right = j == n - 1 || dist[j + 1] > dist[j]
                if left && right {
                    let m = (i + j) / 2
                    passes[k].append((m, dist[m] / s2 + t.straightPenalty * straight[m]))
                }
                i = j + 1
            }
            // The path's end is the last letter's place, closest or not.
            let de = d2(p[n - 1], c)
            if de <= r2, passes[k].last?.i != n - 1 { passes[k].append((n - 1, de / s2)) }
            let ds = d2(p[0], c)
            if ds <= r2 { startCost[k] = ds / s2 }
        }
        // What the path does between the points of two consecutive letters
        // that the straight line between their keys does not: how far it
        // strays from the line (squared distance summed along the path, in
        // sigmas) and how much longer it is (keys, in sigmas). The path is
        // resampled evenly, so its length from i to j is (j - i) * step.
        func shape(_ i: Int, _ j: Int, _ a: SwipePoint, _ b: SwipePoint) -> Double {
            let vx = b.x - a.x, vy = b.y - a.y, vv = vx * vx + vy * vy
            let detour = max(Double(j - i) * t.step - vv.squareRoot() - 0.3, 0)
            guard j - i > 1 else { return t.detourWeight * detour / t.sigma }
            var sum = 0.0
            for k in (i + 1)..<j {
                let wx = p[k].x - a.x, wy = p[k].y - a.y
                let u = vv > 0 ? min(max((wx * vx + wy * vy) / vv, 0), 1) : 0
                let dx = wx - u * vx, dy = wy - u * vy
                sum += dx * dx + dy * dy
            }
            return t.shapeWeight * sum * t.step / s2 + t.detourWeight * detour / t.sigma
        }

        typealias Row = [(i: Int, cost: Double)]
        var bestAt = [Double](repeating: .infinity, count: n)   // best partial cost ending at each point
        var results: [(bytes: [UInt8], score: Double, cost: Int)] = []
        var cutoff = Double.infinity                  // score of the limit-th result so far
        let keep = max(limit, 1) + 4                  // a few spare: case and duplicates
        var visited = 0
        var bytes: [UInt8] = []
        let maxDepth = 60
        var states = [KalDFA.State](repeating: KalDFA.State(), count: maxDepth + 1)
        var copies = [KalDFA.Copy](repeating: KalDFA.Copy(), count: maxDepth + 1)

        func record(_ score: Double, _ cost: Int) {
            if let e = results.firstIndex(where: { $0.bytes == bytes }) {
                if score < results[e].score { results[e] = (bytes, score, cost) } else { return }
            } else {
                results.append((bytes, score, cost))
            }
            results.sort { $0.score < $1.score }
            if results.count > keep { results.removeLast() }
            if results.count >= keep { cutoff = results[keep - 1].score }
        }

        func visit(_ u: Int32, _ c: Int, _ d: Int, _ row: Row, _ prevKey: Int, _ cost: Int) {
            visited += 1
            if visited > t.budget { return }
            dfa.load(state: u, into: &states[d])
            dfa.load(copy: c, of: states[d], into: &copies[d])
            if d > 0, states[d].isFinal, let last = row.last, last.i == n - 1 {
                let fc = cost + copies[d].finalWeight
                record(last.cost + t.morphWeight * Double(fc), fc)
            }
            guard d < maxDepth else { return }
            // Children: extend the alignment by one letter each.
            var kids: [(j: Int, row: Row, key: Int, lb: Double)] = []
            for j in 0..<states[d].arcCount {
                let sym = Int(dfa.symbolID(states[d], j))
                let k = keyOf[sym]
                guard k >= 0 else { continue }
                if let o = onlyBytes {
                    let sb = dfa.symbolBytes(UInt8(sym))
                    guard bytes.count + sb.count <= o.count,
                          sb.elementsEqual(o[bytes.count..<(bytes.count + sb.count)]) else { continue }
                }
                let w = Double(copies[d].weights[j])
                var next: Row = []
                if d == 0 {
                    if startCost[k].isFinite { next = [(0, startCost[k])] }
                } else if k == prevKey {
                    // a doubled letter: same place, small charge
                    next = row.map { ($0.i, $0.cost + t.doublePenalty) }
                } else {
                    let a = centers[prevKey], b = centers[k]
                    let ab = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
                    let floor = t.morphWeight * (Double(cost) + w)
                    for q in passes[k] {
                        var best = Double.infinity
                        for r in row where r.i < q.i {
                            // the detour alone, cheap, before the full shape
                            let detour = max(Double(q.i - r.i) * t.step - ab - 0.3, 0)
                            if r.cost + q.cost + t.detourWeight * detour / t.sigma + floor >= min(cutoff, best + floor) { continue }
                            let v = r.cost + shape(r.i, q.i, a, b)
                            if v < best { best = v }
                        }
                        guard best.isFinite else { continue }
                        let v = best + q.cost
                        if v > bestAt[q.i] + t.beam { continue }
                        if v < bestAt[q.i] { bestAt[q.i] = v }
                        next.append((q.i, v))
                    }
                }
                guard !next.isEmpty else { continue }
                if capital[sym] { next = next.map { ($0.i, $0.cost + t.capitalPenalty) } }
                let lb = next.map(\.cost).min()! + t.morphWeight * (Double(cost) + w)
                if lb >= cutoff { continue }
                kids.append((j, next, k, lb))
            }
            kids.sort { $0.lb < $1.lb }
            for kid in kids {
                if kid.lb >= cutoff || visited > t.budget { break }
                let j = kid.j
                let sym = dfa.symbolID(states[d], j)
                let target = states[d].targets[dfa.targetIndex(states[d], j)]
                let sb = dfa.symbolBytes(sym)
                bytes.append(contentsOf: sb)
                visit(target, Int(copies[d].targetCopies[j]), d + 1, kid.row, kid.key,
                      cost + Int(copies[d].weights[j]))
                bytes.removeLast(sb.count)
            }
        }
        visit(KalDFA.startState, 0, 0, [], -1, 0)

        let out = results.prefix(limit).map {
            SwipeCandidate(word: String(decoding: $0.bytes, as: UTF8.self), score: $0.score, morphCost: $0.cost)
        }
        return (Array(out), visited)
    }

    /// Evenly spaced points along the path, `step` apart.
    static func resample(_ raw: [SwipePoint], step: Double) -> [SwipePoint] {
        guard var prev = raw.first else { return [] }
        var out = [prev]
        var carry = 0.0
        for q in raw.dropFirst() {
            var dx = q.x - prev.x, dy = q.y - prev.y
            var len = (dx * dx + dy * dy).squareRoot()
            while carry + len >= step, len > 0 {
                let f = (step - carry) / len
                prev = SwipePoint(prev.x + dx * f, prev.y + dy * f)
                out.append(prev)
                dx = q.x - prev.x; dy = q.y - prev.y
                len = (dx * dx + dy * dy).squareRoot()
                carry = 0
            }
            carry += len
            prev = q
        }
        if let last = raw.last, out.last != last { out.append(last) }
        return out
    }
}
