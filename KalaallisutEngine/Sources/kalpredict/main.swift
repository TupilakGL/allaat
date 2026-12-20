import Foundation
import KalaallisutEngine

// Differential-test driver: mirrors tools/kalbatch.c so the two can be compared.
//   kalpredict <kal.dfa> <kal.frq> <kal.bg> [--accepts|--batch|--complete|--correct] [queries...]
// A query starting with '+' asks for next-word predictions after that word.
// With no queries, reads them from stdin (one per line).

let args = CommandLine.arguments
guard args.count >= 4 else {
    FileHandle.standardError.write(Data("usage: kalpredict kal.dfa kal.frq kal.bg [--accepts|--batch|--complete|--correct] [queries...]\n".utf8))
    exit(2)
}
let mode = args.count > 4 && args[4].hasPrefix("--") ? args[4] : "--complete"
var queries = Array(args.dropFirst(args.count > 4 && args[4].hasPrefix("--") ? 5 : 4))

func run(_ p: Predictor, _ q: String) -> [Suggestion] {
    q.hasPrefix("+") ? p.nextWords(after: String(q.dropFirst()), limit: 8)
                     : p.complete(q, limit: 8)
}

do {
    let p = try Predictor(dfaPath: args[1], freqPath: args[2], bigramPath: args[3])
    if queries.isEmpty {
        while let line = readLine(strippingNewline: true), !line.isEmpty { queries.append(line) }
    }
    switch mode {
    case "--bench":
        runBench(p)
    case "--trace":
        // What the keyboard computes at each keystroke of a word, and how long.
        for w in queries {
            var prefix = ""
            for ch in w {
                prefix.append(ch)
                let t0 = Date()
                var s = p.complete(prefix, limit: 3)
                var kind = "complete"
                if s.isEmpty, p.learnableForm(prefix, sentenceStart: false) == nil {
                    s = p.corrections(of: prefix, sentenceStart: false, limit: 3); kind = "CORRECT"
                }
                let ms = Date().timeIntervalSince(t0) * 1000
                print("\(prefix.padding(toLength: 16, withPad: " ", startingAt: 0)) \(kind.padding(toLength: 8, withPad: " ", startingAt: 0)) \(String(format: "%6.2f", ms)) ms  \(s.map(\.word).joined(separator: " "))")
            }
        }
    case "--keyboard":
        // What the keyboard's bar shows while typing (slips forgiven), top 3.
        for q in queries {
            print("\(q)\t" + p.completeForgiving(q, limit: 5, personal: nil).prefix(3).map(\.word).joined(separator: "|"))
        }
    case "--neural-eval":
        // kalpredict dfa frq bg --neural-eval kal-neural.bin sentences.txt…
        // Re-ranks the keyboard's own candidates with the neural model and
        // compares with the plain ranking: letters saved while typing each
        // word, and next-word hits. Hybrid = reciprocal-rank fusion.
        let lm = try NeuralLM(path: queries[0])
        let sentences = queries.dropFirst().flatMap {
            (try? String(contentsOfFile: $0, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        }
        let mixes: [Double] = [0, 0.25, 0.5, 0.75, 1]           // neural share; 0 = plain ranking
        func order(_ c: [String], _ ctx: NeuralLM.State, _ m: Double) -> [String] {
            if m == 0 || c.count < 2 { return c }
            let sc = c.map { lm.score($0.lowercased(), after: ctx) ?? -.infinity }
            let nr = c.indices.sorted { sc[$0] != sc[$1] ? sc[$0] > sc[$1] : $0 < $1 }
            var nrank = [Int](repeating: 0, count: c.count)
            for (r, i) in nr.enumerated() { nrank[i] = r }
            let f = c.indices.map { (1 - m) / (5 + Double($0)) + m / (5 + Double(nrank[$0])) }
            return c.indices.sorted { f[$0] != f[$1] ? f[$0] > f[$1] : $0 < $1 }.map { c[$0] }
        }
        var saved = [Int](repeating: 0, count: mixes.count), letters = 0
        var c1 = [Int](repeating: 0, count: mixes.count), c3 = c1, n1 = c1, n3 = c1
        var cases = 0, nexts = 0, ms = 0.0, scored = 0
        for line in sentences {
            let ws = NeuralLM.words(line)
            for (i, target) in ws.enumerated() {
                let ctx = lm.prime(context: Array(ws[..<i]))
                letters += target.count
                for (mi, m) in mixes.enumerated() {
                    var got = false
                    for k in 1..<max(1, target.count) where !got {
                        let pre = String(target.prefix(k))
                        let t0 = Date()
                        let cand = p.completeForgiving(pre, limit: 8, personal: nil).map(\.word)
                        let top = Array(order(cand, ctx, m).prefix(3))
                        if m == 1 { ms += Date().timeIntervalSince(t0) * 1000; scored += 1 }
                        if top.contains(target) { saved[mi] += target.count - k; got = true }
                    }
                    if target.count >= 2 {
                        let pre = String(target.prefix((target.count + 1) / 2))
                        let top = Array(order(p.completeForgiving(pre, limit: 8, personal: nil).map(\.word), ctx, m).prefix(3))
                        if mi == 0 { cases += 1 }
                        if top.first == target { c1[mi] += 1 }
                        if top.contains(target) { c3[mi] += 1 }
                    }
                    if i > 0 {
                        let cand = p.nextWords(after: ws[i - 1], limit: 8).map(\.word)
                        let top = Array(order(cand, ctx, m).prefix(3))
                        if mi == 0 { nexts += 1 }
                        if top.first == target { n1[mi] += 1 }
                        if top.contains(target) { n3[mi] += 1 }
                    }
                }
            }
        }
        print("\(sentences.count) sentences, \(letters) letters, \(cases) half-typed words, \(nexts) next-word cases")
        for (mi, m) in mixes.enumerated() {
            print(String(format: "neural %3.0f%%  letters saved %5.1f%%  half-word top1 %5.1f%% top3 %5.1f%%  next top1 %5.1f%% top3 %5.1f%%",
                         m * 100, 100 * Double(saved[mi]) / Double(letters), 100 * Double(c1[mi]) / Double(cases),
                         100 * Double(c3[mi]) / Double(cases), 100 * Double(n1[mi]) / Double(max(1, nexts)),
                         100 * Double(n3[mi]) / Double(max(1, nexts))))
        }
        print(String(format: "time per keystroke with neural re-ranking: %.2f ms", ms / Double(max(1, scored))))
        // Next word, empty slots filled from the most frequent words, neural-ranked.
        if let env = ProcessInfo.processInfo.environment["KAL_FREQ_TEXT"],
           let txt = try? String(contentsOfFile: env, encoding: .utf8) {
            for pool in [16, 64, 256] {
            let common = txt.split(separator: "\n").compactMap { l -> (String, Int)? in
                let f = l.split(separator: "\t"); return f.count == 2 ? (String(f[0]), Int(f[1]) ?? 0) : nil
            }.sorted { $0.1 > $1.1 }.prefix(pool).map(\.0)
            var h1 = 0, h3 = 0, filled = 0, t0 = Date(), calls = 0
            for line in sentences {
                let ws = NeuralLM.words(line)
                for i in ws.indices.dropFirst() {
                    let ctx = lm.prime(context: Array(ws[..<i]))
                    var top = order(p.nextWords(after: ws[i - 1], limit: 8).map(\.word), ctx, 1).prefix(3).map { $0 }
                    if top.count < 3 {
                        filled += 1; calls += 1
                        let extra = common.filter { !top.contains($0) && $0 != ws[i - 1] }
                        let sc = extra.map { lm.score($0, after: ctx) ?? -.infinity }
                        top += extra.indices.sorted { sc[$0] > sc[$1] }.prefix(3 - top.count).map { extra[$0] }
                    }
                    if top.first == ws[i] { h1 += 1 }
                    if top.contains(ws[i]) { h3 += 1 }
                }
            }
            print(String(format: "next word + %d common words in empty slots (%d cases filled): top1 %5.1f%% top3 %5.1f%%  %.1f ms per fill",
                         pool, filled, 100 * Double(h1) / Double(nexts), 100 * Double(h3) / Double(nexts),
                         Date().timeIntervalSince(t0) * 1000 / Double(max(1, calls))))
            }
        }
    case "--correct":
        for w in queries {
            let v = p.isValid(w) ? "(valid)" : p.corrections(of: w, sentenceStart: false, limit: 3).map(\.word).joined(separator: "  ")
            print("\(w.padding(toLength: 22, withPad: " ", startingAt: 0)) → \(v)")
        }
    case "--accepts":
        for w in queries { print("\(w)\t\(p.isValid(w) ? 1 : 0)") }
    case "--batch":
        for q in queries {
            let joined = run(p, q).map { "\($0.word):\($0.fromMorphology ? 1 : 0)" }.joined(separator: "|")
            print("\(q)\t\(joined)")
        }
    default:
        for q in queries {
            let s = run(p, q)
            print("=== \"\(q)\"")
            if s.isEmpty { print("   (no completion)") }
            for c in s {
                print("   \(c.word.padding(toLength: max(32, c.word.count), withPad: " ", startingAt: 0)) \(c.fromMorphology ? "· morphology" : "")")
            }
            print("")
        }
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
