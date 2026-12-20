import Foundation

/// A long-running `flookup -b` process over kal.foma: one for analysis
/// (surface → analyses), one for generation (analysis → surface forms).
/// Kept open because loading the 51 MB transducer takes a moment.
final class Flookup: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private let lock = NSLock()

    init(inverse: Bool) throws {
        process.executableURL = Paths.flookup
        process.arguments = (inverse ? ["-i"] : []) + ["-b", Paths.foma.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
    deinit { process.terminate() }

    /// All results for one input; empty when the analyser has none.
    func lookup(_ s: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        let clean = s.replacingOccurrences(of: "\n", with: " ")
        input.fileHandleForWriting.write(Data((clean + "\n").utf8))
        var results: [String] = []
        while let line = readLine(), !line.isEmpty {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, parts[1] != "+?" { results.append(String(parts[1])) }
        }
        return results
    }

    private func readLine() -> String? {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer.removeSubrange(buffer.startIndex...nl)
                return String(decoding: line, as: UTF8.self)
            }
            let d = output.fileHandleForReading.availableData
            if d.isEmpty { return nil }
            buffer.append(d)
        }
    }
}

/// Morphological cost per analysis, mirroring tools/morphcost.h (which the
/// keyboard's ranking is built from) — in its half units: a plain inflection
/// is 2, possessives and questions 3. Shown divided by 2.
enum MorphCost {
    private static let zero: Set<String> = ["+nn","+nv","+vn","+vv","+N","+V","+Prop","+Pron","+part","+Num","+Interj",
        "+PersPron","+DemPron","+IndefPron","+IntPron","+ReflPron","+DivPron","+Abs","+Sg","+Ind","+3Sg"]
    private static let table: [String: Int] = [
        "+Rel":2,"+Lok":2,"+Pl":2,"+Par":2,"+Cau":2,"+3SgO":2,"+1Sg":2,"+3Pl":2,"+Refl":2,"+Loan":2,"+Ord":2,
        "+3SgPoss":3,"+1SgPoss":3,"+Int":3,"+2Sg":3,
        "+Trm":4,"+Abl":4,"+Ins":4,"+Con":4,"+Imp":4,"+Inf":4,"+1Pl":4,"+4Sg":4,"+4Pl":4,"+3PlO":4,"+1SgO":4,"+2SgO":4,
        "+3PlPoss":4,"+2SgPoss":4,"+1PlPoss":4,"+Attr":4,"+Comp":4,"+Coll":4,
        "+Via":6,"+Aeq":6,"+Opt":6,"+InfNeg":6,"+Ite":6,"+2Pl":6,"+Du":6,"+1PlO":6,"+2PlO":6,"+4SgO":6,"+4PlO":6,"+Abbr":6,
        "+4SgPoss":6,"+4PlPoss":6,
        "+2PlPoss":8,"+1Du":8,"+Vok":8,"+Arch":8,"+Mailadresse":12]
    /// In half units.
    static func of(_ analysis: String) -> Int {
        var total = 0
        for part in analysis.split(separator: "+").dropFirst() {
            let tag = "+" + part
            if zero.contains(tag) { continue }
            if let c = table[tag] { total += c; continue }
            // ALL-CAPS morphemes (derivations, clitics — also those spelled
            // out letter by letter), possibly fused with '='
            var c = 0
            for seg in part.split(separator: "=") where !seg.isEmpty {
                if seg.allSatisfy({ $0.isUppercase || $0.isNumber }) { c += 4 } else if !["nn","nv","vn","vv"].contains(String(seg)) { c += 2 }
            }
            total += max(c, 2)
        }
        return total
    }
    /// A half-unit cost as shown to people: 3 → "1.5".
    static func show(_ half: Int?) -> String {
        guard let h = half else { return "–" }
        return h % 2 == 0 ? "\(h / 2)" : String(format: "%.1f", Double(h) / 2)
    }
}
