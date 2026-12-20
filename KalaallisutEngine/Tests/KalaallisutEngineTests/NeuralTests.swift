import XCTest
@testable import KalaallisutEngine

final class NeuralTests: XCTestCase {
    private var here: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent() }
    private var model: String {
        here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ios/Keyboard/kal-neural.bin").path
    }

    /// The Swift forward pass reproduces the package's reference logits.
    func testMatchesReferenceLogits() throws {
        let lm = try NeuralLM(path: model)
        let v = [UInt8](try Data(contentsOf: here.appendingPathComponent("neural_vector.bin")))
        func u32(_ o: Int) -> Int { Int(v[o]) | Int(v[o+1]) << 8 | Int(v[o+2]) << 16 | Int(v[o+3]) << 24 }
        let n = u32(0), nv = u32(4)
        XCTAssertEqual(nv, lm.vocab.count)
        let ids = (0..<n).map { u32(8 + 4 * $0) }
        var ref = [Float](repeating: 0, count: n * nv)
        ref.withUnsafeMutableBytes { $0.copyBytes(from: v[(8 + 4 * n)...]) }
        var s = lm.start()
        var worst: Float = 0
        for (t, id) in ids.enumerated() {
            lm.feed(id, &s)
            let z = lm.logits(s)
            for i in 0..<nv { worst = max(worst, abs(z[i] - ref[t * nv + i])) }
        }
        XCTAssertLessThan(worst, 1e-4, "max logit difference \(worst)")
    }

    func testTokenizerAndScoring() throws {
        let lm = try NeuralLM(path: model)
        XCTAssertEqual(lm.tokens(of: "qanoq").map { lm.vocab[$0] }, ["qanoq"])
        XCTAssertEqual(NeuralLM.words("Qanoq, ippit?"), ["qanoq", "ippit"])
        XCTAssertNil(lm.score("xylofon", after: lm.prime(context: [])))
        // a word the model has seen in this context outscores a jumble
        let s = lm.prime(context: ["qanoq"])
        XCTAssertGreaterThan(lm.score("ippit", after: s)!, lm.score("tuqqissaa", after: s)!)
    }
    /// Next-word re-ranking only re-orders the corpus continuations.
    func testNextWordsAreOnlyReordered() throws {
        let kb = URL(fileURLWithPath: model).deletingLastPathComponent()
        let root = kb.deletingLastPathComponent().deletingLastPathComponent()
        let p = try Predictor(dfaPath: root.appendingPathComponent("build/kal.dfa").path,
                              freqPath: kb.appendingPathComponent("kal-ai.frq").path,
                              bigramPath: kb.appendingPathComponent("kal-ai.bg").path)
        let plain = p.nextWords(after: "ullumi", limit: 8).map(\.word)
        p.neural = try NeuralLM(path: model)
        let ranked = p.nextWords(after: "ullumi", limit: 8, sentence: ["ullumi"]).map(\.word)
        XCTAssertGreaterThan(plain.count, 2)
        XCTAssertEqual(Set(ranked), Set(plain))
        // without a sentence (or a model) nothing changes
        XCTAssertEqual(p.nextWords(after: "ullumi", limit: 8, sentence: []).map(\.word), plain)
    }
}
