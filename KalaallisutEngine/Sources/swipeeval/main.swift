import Foundation
import KalaallisutEngine

// Swipe-typing evaluation: generates a finger path for each test word and
// measures where the decoder ranks the word.
//
//   swipeeval <kal.dfa> <kal.frq> <forms.tsv> [--count N] [--noise σ] [--seed S]
//             [--sigma x] [--radius x] [--shape x] [--morph x] [--double x]
//             [--budget n] [--misses file]
//
// A path is what a thumb draws: the word's keys in order (a doubled letter is
// one key — a swipe cannot show length), each corner off-centre by a random
// finger error of `noise` keys, joined by a smooth curve whose corners are cut
// as a moving thumb cuts them.

let args = CommandLine.arguments
guard args.count >= 4 else {
    FileHandle.standardError.write(Data("usage: swipeeval kal.dfa kal.frq forms.tsv [options]\n".utf8))
    exit(2)
}
func opt(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let count = Int(opt("--count") ?? "") ?? 2000
let noise = Double(opt("--noise") ?? "") ?? 0.2
let cut = Double(opt("--cut") ?? "") ?? 0.2
var seed = UInt64(opt("--seed") ?? "") ?? 1
var tuning = SwipeTuning()
if let v = opt("--sigma").flatMap(Double.init) { tuning.sigma = v }
if let v = opt("--radius").flatMap(Double.init) { tuning.radius = v }
if let v = opt("--shape").flatMap(Double.init) { tuning.shapeWeight = v }
if let v = opt("--detour").flatMap(Double.init) { tuning.detourWeight = v }
if let v = opt("--morph").flatMap(Double.init) { tuning.morphWeight = v }
if let v = opt("--double").flatMap(Double.init) { tuning.doublePenalty = v }
if let v = opt("--straight").flatMap(Double.init) { tuning.straightPenalty = v }
if let v = opt("--beam").flatMap(Double.init) { tuning.beam = v }
if let v = opt("--budget").flatMap(Int.init) { tuning.budget = v }

// Deterministic randomness (SplitMix64), so runs compare.
@MainActor func rand() -> Double {
    seed &+= 0x9E3779B97F4A7C15
    var z = seed
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
}
@MainActor func gauss() -> Double {
    let u = max(rand(), 1e-12), v = rand()
    return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
}

let keys = SwipeKeys.standard

/// The word's keys with doubled letters collapsed.
func keySequence(_ w: String) -> [Character] {
    var out: [Character] = []
    for c in w where out.last != c { out.append(c) }
    return out
}

@MainActor func synthesize(_ word: String) -> [SwipePoint] {
    let seq = keySequence(word)
    var pts = seq.map { c -> SwipePoint in
        let k = keys.centers[c]!
        return SwipePoint(k.x + gauss() * noise, k.y + gauss() * noise)
    }
    if pts.count == 1 { pts.append(SwipePoint(pts[0].x + 0.05, pts[0].y)) }
    // Catmull-Rom through the corners, sampled finely along each segment.
    var dense: [SwipePoint] = []
    for i in 0..<(pts.count - 1) {
        let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(i + 2, pts.count - 1)]
        let len = ((p2.x - p1.x) * (p2.x - p1.x) + (p2.y - p1.y) * (p2.y - p1.y)).squareRoot()
        let steps = max(Int(len / 0.01), 4)
        for s in 0..<steps {
            let t = Double(s) / Double(steps), t2 = t * t, t3 = t2 * t
            func f(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
            }
            dense.append(SwipePoint(f(p0.x, p1.x, p2.x, p3.x), f(p0.y, p1.y, p2.y, p3.y)))
        }
    }
    dense.append(pts.last!)
    // Evenly spaced every 0.05 keys along the curve.
    var even: [SwipePoint] = [dense[0]]
    var run = 0.0
    for i in 1..<dense.count {
        run += ((dense[i].x - dense[i-1].x) * (dense[i].x - dense[i-1].x) + (dense[i].y - dense[i-1].y) * (dense[i].y - dense[i-1].y)).squareRoot()
        if run >= 0.05 { even.append(dense[i]); run = 0 }
    }
    if even.last! != dense.last! { even.append(dense.last!) }
    // Corner cutting: a moving average over ±`cut` keys of path.
    let w = max(Int(cut / 0.05), 0)
    var smooth: [SwipePoint] = []
    for i in 0..<even.count {
        let lo = max(0, i - w), hi = min(even.count - 1, i + w)
        let r = min(i - lo, hi - i)                       // symmetric: ends stay put
        var sx = 0.0, sy = 0.0
        for k in (i - r)...(i + r) { sx += even[k].x; sy += even[k].y }
        smooth.append(SwipePoint(sx / Double(2 * r + 1), sy / Double(2 * r + 1)))
    }
    return smooth
}

if let dbg = opt("--word") {
    // Where the path passes each of the word's keys (diagnostics).
    let path = synthesize(dbg)
    var even: [SwipePoint] = [path[0]]
    var carry = 0.0
    for i in 1..<path.count {
        carry += ((path[i].x - path[i-1].x) * (path[i].x - path[i-1].x) + (path[i].y - path[i-1].y) * (path[i].y - path[i-1].y)).squareRoot()
        if carry >= tuning.step { even.append(path[i]); carry = 0 }
    }
    print("points \(even.count)")
    for c in keySequence(dbg) {
        let k = keys.centers[c]!
        let ds = even.map { (($0.x - k.x) * ($0.x - k.x) + ($0.y - k.y) * ($0.y - k.y)).squareRoot() }
        var runs: [String] = []
        var i = 0
        while i < ds.count {
            if ds[i] <= tuning.radius {
                var b = i; var j = i
                while j < ds.count, ds[j] <= tuning.radius { if ds[j] < ds[b] { b = j }; j += 1 }
                runs.append("\(i)-\(j - 1)@\(b)(\(String(format: "%.2f", ds[b])))")
                i = j
            } else { i += 1 }
        }
        print("\(c): " + runs.joined(separator: " "))
    }
    exit(0)
}

// Test words: lowercase, letters the keyboard has.
let letters = Set("qwertyuiopasdfghjklzxcvbnm")
let all = (try! String(contentsOfFile: args[3], encoding: .utf8))
    .split(separator: "\n")
    .compactMap { $0.split(separator: "\t").last.map(String.init) }
    .filter { $0.count >= 2 && $0.allSatisfy { letters.contains($0) } }
var seen = Set<String>()
let unique = all.filter { seen.insert($0).inserted }
let stride = max(unique.count / count, 1)
let words = Swift.stride(from: 0, to: unique.count, by: stride).prefix(count).map { unique[$0] }

let predictor = try Predictor(dfaPath: args[1], freqPath: args[2], bigramPath: nil)

var top1 = 0, top3 = 0, missing = 0, sameKeys = 0, unreached = 0, unalignable = 0
var times: [Double] = [], visits: [Int] = []
var misses: [String] = []
for w in words {
    let path = synthesize(w)
    let t0 = DispatchTime.now().uptimeNanoseconds
    let (c, v) = predictor.decodeSwipeWithStats(path, limit: 3, tuning: tuning)
    times.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
    visits.append(v)
    let rank = c.firstIndex { $0.word == w }
    if rank == 0 { top1 += 1 }
    if let r = rank, r < 3 { top3 += 1 }
    if rank == nil { missing += 1 }
    if rank != 0 {
        // Beaten by a word with the very same keys: no path could tell them apart.
        if let first = c.first, keySequence(first.word) == keySequence(w) { sameKeys += 1 }
        // The word's own score: worse than the winner's (a scoring problem)
        // or better (the search never reached it)?
        let own = predictor.decodeSwipeWithStats(path, limit: 1, tuning: tuning, only: w).candidates.first
        if let o = own, let f = c.first, o.score < f.score { unreached += 1 }
        if own == nil { unalignable += 1 }
        misses.append("\(w)\t\(rank.map { String($0 + 1) } ?? "-")\town \(own.map { String(format: "%.1f", $0.score) } ?? "none")\t" + c.map { "\($0.word)(\(String(format: "%.1f", $0.score)))" }.joined(separator: " "))
    }
}
times.sort(); visits.sort()
let n = Double(words.count)
func pct(_ x: Int) -> String { String(format: "%.1f%%", Double(x) / n * 100) }
print("words \(words.count)  noise \(noise)  sigma \(tuning.sigma) radius \(tuning.radius) shape \(tuning.shapeWeight) detour \(tuning.detourWeight) morph \(tuning.morphWeight) double \(tuning.doublePenalty) straight \(tuning.straightPenalty) beam \(tuning.beam)")
print("top1 \(pct(top1))  top3 \(pct(top3))  not found \(pct(missing))  lost to same-key word \(pct(sameKeys))")
print("misses where the search missed a better-scoring word \(pct(unreached)); word cannot be aligned to its path \(pct(unalignable))")
print(String(format: "time ms: median %.1f  p95 %.1f  max %.1f   visits median %d  max %d",
             times[times.count / 2], times[Int(Double(times.count) * 0.95)], times.last!,
             visits[visits.count / 2], visits.last!))
if let f = opt("--misses") {
    try misses.joined(separator: "\n").write(toFile: f, atomically: true, encoding: .utf8)
}
