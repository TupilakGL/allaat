import Foundation
import KalaallisutEngine

// Slip-tolerant completion, measured: how early the intended word reaches the
// three suggestions when typed cleanly (must not get worse) and when typed
// with one slip (a neighbouring key, or a doubled letter missed).
//
//   slipeval <kal.dfa> <kal.frq> <forms.tsv> [--count N] [--penalty P] [--seed S]

let args = CommandLine.arguments
func opt(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
let count = Int(opt("--count") ?? "") ?? 600
let penalty = Int(opt("--penalty") ?? "") ?? Predictor.slipPenalty
var seed = UInt64(opt("--seed") ?? "") ?? 7
@MainActor func rnd(_ n: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Int((seed >> 33) % UInt64(n))
}

let letters = Set("qwertyuiopasdfghjklzxcvbnm")
var seen = Set<String>()
let all = (try! String(contentsOfFile: args[3], encoding: .utf8)).split(separator: "\n")
    .compactMap { $0.split(separator: "\t").last.map(String.init) }
    .filter { $0.count >= 6 && $0.allSatisfy { letters.contains($0) } && seen.insert($0).inserted }
let step = max(all.count / count, 1)
let words = opt("--only").map { [$0] } ?? stride(from: 0, to: all.count, by: step).prefix(count).map { all[$0] }
let p = try Predictor(dfaPath: args[1], freqPath: args[2], bigramPath: nil)

let neighbours: [Character: [Character]] = {
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]; let ind: [Double] = [0, 0.5, 1.5]
    var pos: [Character: (Double, Int)] = [:]
    for (r, row) in rows.enumerated() { for (i, c) in row.enumerated() { pos[c] = (ind[r] + Double(i), r) } }
    var out: [Character: [Character]] = [:]
    for (c, (x, r)) in pos { out[c] = pos.filter { $0.key != c && abs($0.value.1 - r) <= 1 && abs($0.value.0 - x) <= ($0.value.1 == r ? 1 : 0.75) }.map(\.key) }
    return out
}()

/// Letters typed before `word` is among the three suggestions (nil: never).
func firstSeen(_ typed: [Character], _ word: String, from: Int, forgiving: Bool) -> Int? {
    guard max(from, 1) < typed.count else { return nil }   // slip in the last letter: nothing left to predict
    for k in max(from, 1)..<typed.count {
        let prefix = String(typed[..<k])
        let s = forgiving ? p.completeForgiving(prefix, limit: 3, personal: nil, penalty: penalty)
                          : p.complete(prefix, limit: 3)
        if s.contains(where: { $0.word == word }) { return k }
    }
    return nil
}

struct Tally { var found = 0, letters = 0, total = 0
    mutating func add(_ k: Int?, _ n: Int) { total += 1; if let k { found += 1; letters += n - k } }
    var text: String { String(format: "suggested early %5.1f%%   letters saved %5.1f%%", Double(found) / Double(total) * 100, Double(letters) / Double(max(lettersTyped, 1)) * 100) }
    var lettersTyped = 0
}
var cleanPlain = Tally(), cleanForgive = Tally(), slipPlain = Tally(), slipForgive = Tally(), dblForgive = Tally()
var times: [Double] = []
for w in words {
    if args.contains("--trace") { FileHandle.standardError.write(Data((w + "\n").utf8)) }
    let chars = Array(w)
    cleanPlain.lettersTyped += chars.count; cleanForgive.lettersTyped += chars.count
    cleanPlain.add(firstSeen(chars, w, from: 1, forgiving: false), chars.count)
    let t0 = DispatchTime.now().uptimeNanoseconds
    cleanForgive.add(firstSeen(chars, w, from: 1, forgiving: true), chars.count)
    times.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 / Double(chars.count - 1))
    // one neighbouring-key slip, not on the first letter
    var slipped = chars
    let i = 1 + rnd(chars.count - 2)
    if let ns = neighbours[chars[i]], !ns.isEmpty { slipped[i] = ns[rnd(ns.count)] }
    slipPlain.lettersTyped += chars.count; slipForgive.lettersTyped += chars.count
    slipPlain.add(firstSeen(slipped, w, from: i + 1, forgiving: false), chars.count)
    slipForgive.add(firstSeen(slipped, w, from: i + 1, forgiving: true), chars.count)
    // a doubled letter missed (where the word has one)
    if let j = (1..<chars.count).first(where: { chars[$0] == chars[$0 - 1] }) {
        var short = chars; short.remove(at: j)
        dblForgive.lettersTyped += chars.count
        dblForgive.add(firstSeen(short, w, from: j + 1, forgiving: true), chars.count)
    }
}
times.sort()
print("words \(words.count), penalty \(penalty)")
print("clean,  plain     : \(cleanPlain.text)")
print("clean,  forgiving : \(cleanForgive.text)")
print("slip,   plain     : \(slipPlain.text)")
print("slip,   forgiving : \(slipForgive.text)")
print("double missed, forgiving: \(dblForgive.text)  (\(dblForgive.total) words)")
print(String(format: "time per keystroke ms: median %.2f  p95 %.2f  max %.2f", times[times.count / 2], times[Int(Double(times.count) * 0.95)], times.last!))
