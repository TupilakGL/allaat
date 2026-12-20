import XCTest
@testable import KalaallisutEngine

final class PlaceNamesTests: XCTestCase {
    private func names(_ words: [String]) -> [Suggestion] {
        words.map { Suggestion(word: $0, frequency: 0, fromMorphology: true) }
    }

    func testStreetFromFourCapitalisedLetters() {
        XCTAssertEqual(PlaceNames.street("Qimm"), "Qimmeqarfik")
        XCTAssertEqual(PlaceNames.street("Imiil"), "Imiilersuup Aqqutaa")
        XCTAssertNil(PlaceNames.street("Qim"), "three letters are too few")
        XCTAssertNil(PlaceNames.street("qimm"), "only a capitalised word")
        XCTAssertNil(PlaceNames.street("Qimmeqarfik"), "already written in full")
    }

    func testStreetGoesInTheLastSlotAndTownInTheMiddle() {
        // not from the first letters when streets are off (sentence start)
        XCTAssertEqual(PlaceNames.boost(names(["a", "b", "c"]), prefix: "Quja", limit: 3, streets: false)
            .map(\.word), ["a", "b", "c"])
        XCTAssertEqual(PlaceNames.boost(names(["a", "b", "c"]), prefix: "Quja", limit: 3).last?.word, "Qujanarteq")
        // a street's next word still comes, e.g. after "Prs. " (a sentence start)
        XCTAssertEqual(PlaceNames.boost(names(["a", "b", "c"]), prefix: "B", before: "Prs. ", limit: 3,
                                        streets: false)[1].word, "Benediktesvej")
        let s = PlaceNames.boost(names(["a", "b", "c"]), prefix: "Qimm", limit: 3)
        XCTAssertEqual(s.map(\.word), ["a", "b", "Qimmeqarfik"])
        let t = PlaceNames.boost(names(["a", "b", "c"]), prefix: "Sisi", limit: 3)
        XCTAssertEqual(t.map(\.word), ["a", "Sisimiut", "c"], "a town wins over a street")
    }

    func testNextWordOfAStreet() {
        XCTAssertEqual(PlaceNames.continuation(of: "Ilaa Imiilersuup ", prefix: ""), "Aqqutaa")
        XCTAssertEqual(PlaceNames.continuation(of: "Imiilersuup ", prefix: "Aqq"), "Aqqutaa")
        XCTAssertEqual(PlaceNames.continuation(of: "imiilersuup ", prefix: "aq"), "Aqqutaa")
        XCTAssertEqual(PlaceNames.continuation(of: "Prs. ", prefix: ""), "Benediktesvej")
        XCTAssertEqual(PlaceNames.continuation(of: "Inuusuttut ", prefix: ""), "Aqq.")
        XCTAssertNil(PlaceNames.continuation(of: "Imiilersuup", prefix: ""), "no space yet")
        XCTAssertNil(PlaceNames.continuation(of: "Imiilersuup ", prefix: "Aqqutaa"), "already written")
        XCTAssertNil(PlaceNames.continuation(of: "Xmiilersuup ", prefix: ""))
        let s = PlaceNames.boost(names(["a", "b", "c"]), prefix: "Aq", before: "Imiilersuup ", limit: 3)
        XCTAssertEqual(s.map(\.word), ["a", "Aqqutaa", "c"])
    }

    func testStreetWordsAreNotSlips() {
        XCTAssertTrue(PlaceNames.isStreetWord("Imiilersuup"))
        XCTAssertTrue(PlaceNames.isStreetWord("aadarujuup"))
        XCTAssertFalse(PlaceNames.isStreetWord("zzqq"))
    }

    func testNoStreetIsATownOrHasANumber() {
        let towns = Set(PlaceNames.all)
        for s in PlaceNames.streets {
            XCTAssertFalse(towns.contains(s), s)
            XCTAssertNil(s.rangeOfCharacter(from: .decimalDigits), s)
        }
    }

    func testStreetLookupIsQuick() {
        measure {
            for p in ["Qimm", "Aqqu", "Nuug", "Kang", "Sana", "Zzzz"] { _ = PlaceNames.street(p) }
            _ = PlaceNames.continuation(of: "Imiilersuup ", prefix: "")
        }
    }
}
