import XCTest
@testable import KalaallisutEngine

final class CursorLinesTests: XCTestCase {
    private func move(_ s: String, _ pos: Int, _ d: Int, column: Int? = nil, width: Int = 40) -> Int? {
        let t = Array(s)
        let ls = CursorLines.lines(t, width: width)
        let col = column ?? (pos - ls[CursorLines.lineIndex(of: pos, in: ls)].start)
        return CursorLines.move(t, from: pos, by: d, column: col, width: width)
    }

    func testHardLinesKeepTheColumn() {
        let s = "aappaluttoq\nqorsuk\ntungujortoq"
        // from column 8 of line 1 ("aappalut|toq") down: line 2 is short → its end
        XCTAssertEqual(move(s, 8, +1), 18)            // after "qorsuk"
        // keeping the column, a second move down lands on column 8 of line 3
        XCTAssertEqual(move(s, 18, +1, column: 8), 27)
        // and back up from there
        XCTAssertEqual(move(s, 27, -1, column: 8), 18)
        XCTAssertEqual(move(s, 18, -1, column: 8), 8)
        XCTAssertNil(move(s, 3, -1))                  // first line: nowhere to go
        XCTAssertNil(move(s, 30, +1))                 // last line
    }

    func testLongParagraphWrapsAtWords() {
        let s = "Ullumi sila kusanaqaaq aamma seqinnerpoq ullorlu tamaat anorersuanngilaq"
        let ls = CursorLines.lines(Array(s), width: 20)
        XCTAssertTrue(ls.count > 2)
        for l in ls { XCTAssertLessThanOrEqual(l.end - l.start, 21) }   // a line plus its space
        // every wrapped line starts at a word
        for l in ls.dropFirst() { XCTAssertNotEqual(Array(s)[l.start], " ") }
        // down then up comes back to the same place
        let down = move(s, 3, +1, width: 20)!
        XCTAssertEqual(down - ls[1].start, 3)
        XCTAssertEqual(move(s, down, -1, column: 3, width: 20), 3)
    }

    func testCursorAtAWrapBelongsToTheNextLine() {
        let t = Array("aaaa bbbb cccc")
        let ls = CursorLines.lines(t, width: 5)
        XCTAssertEqual(ls.map { $0.start }, [0, 5, 10])
        XCTAssertEqual(CursorLines.lineIndex(of: 5, in: ls), 1)
        // moving up from column 4 of a wrapped line stops before its trailing space
        XCTAssertEqual(CursorLines.move(t, from: 14, by: -1, column: 4, width: 5), 9)
    }

    func testEmptyTextAndEmptyLines() {
        XCTAssertNil(move("", 0, +1))
        XCTAssertEqual(move("ab\n\ncd", 1, +1), 3)    // the empty line in between
        XCTAssertEqual(move("ab\n\ncd", 3, +1, column: 1), 5)
    }
}
