import XCTest
@testable import KalaallisutEngine

final class DeleteStepsTests: XCTestCase {
    private func left(_ s: String) -> [String] {
        let t = Array(s)
        return DeleteSteps.stops(in: t).map { String(t.dropLast($0)) }
    }

    func testWordByWord() {
        XCTAssertEqual(left("Aqagu Nuummi takuss"), ["Aqagu Nuummi takuss", "Aqagu Nuummi", "Aqagu", ""])
        XCTAssertEqual(left("Aqagu "), ["Aqagu ", ""])
    }

    func testPunctuationGoesWithItsWord() {
        XCTAssertEqual(left("Aluu, qanoq ippit? "), ["Aluu, qanoq ippit? ", "Aluu, qanoq", "Aluu,", ""])
        XCTAssertEqual(left("aap “Aluu” 😀"), ["aap “Aluu” 😀", "aap “Aluu”", "aap", ""])
    }

    func testNothingToDelete() {
        XCTAssertEqual(left(""), [""])
        XCTAssertEqual(left("  "), ["  ", ""])
    }

    func testSentences() {
        let t = Array("Aluu. Qanoq ippit?\nAjunngilanga")
        let ends = DeleteSteps.stops(in: t).filter { DeleteSteps.endsSentence(t, deleting: $0) }
        XCTAssertEqual(ends.map { String(t.dropLast($0)) }, ["Aluu. Qanoq ippit?\n", "Aluu.", ""])
    }
}
