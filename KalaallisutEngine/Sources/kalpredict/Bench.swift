import Foundation
import KalaallisutEngine

/// `kalpredict ... --bench`: worst-case timing per prefix length.
func runBench(_ p: Predictor) {
    let groups: [(String, [String])] = [
        ("1 letter, lower", ["a","i","n","s","t","k","o","u","q","m"]),
        ("1 letter, CAPS",  ["A","I","N","S","T","K","O","U","Q","M"]),
        ("2 letters",       ["aa","il","na","su","ta","ka","oq","ut","qa","ma"]),
        ("5+ letters",      ["illoqarfi","oqaluttuar","naalakkersui","atuarf","Kalaal"]),
    ]
    for (name, qs) in groups {
        var worst = 0.0, total = 0.0
        let reps = 50
        for q in qs {
            let t0 = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<reps { _ = p.complete(q, limit: 3) }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 / Double(reps)
            worst = max(worst, ms); total += ms
        }
        print(String(format: "  %-16@ avg %7.3f ms   worst %7.3f ms", name as NSString, total / Double(qs.count), worst))
    }
}
