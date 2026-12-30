import XCTest
@testable import KalaallisutEngine

final class ArrivalTrackerTests: XCTestCase {
    private let a = UUID(), b = UUID()

    func testOpensDirectly() {
        var t = ArrivalTracker()
        t.appeared(field: a); XCTAssertFalse(t.switchedTo)
        t.disappeared(field: nil, at: 5); t.disappeared(field: nil, at: 5.4)
        t.appeared(field: b); XCTAssertFalse(t.switchedTo)
    }

    func testSwitchAwayAndBack() {
        var t = ArrivalTracker()
        t.appeared(field: a)
        for _ in 0..<2 {
            t.disappeared(field: a, at: 5)
            t.appeared(field: a); XCTAssertTrue(t.switchedTo)
        }
        // closed, then opened again: directly
        t.disappeared(field: nil, at: 12)
        t.appeared(field: b); XCTAssertFalse(t.switchedTo)
    }

    /// iOS ended the process while the other keyboard was up.
    func testRemembersAcrossProcesses() {
        var t = ArrivalTracker()
        t.appeared(field: a); t.disappeared(field: a, at: 5)
        var later = ArrivalTracker(leftField: t.leftField)
        later.appeared(field: a); XCTAssertTrue(later.switchedTo)
    }

    /// Left for another keyboard, then opened in another chat or app: iOS may
    /// open ours directly there, so not certain, so the full strip.
    func testAnotherFieldIsNotCertain() {
        var t = ArrivalTracker()
        t.appeared(field: a); t.disappeared(field: a, at: 5)
        t.appeared(field: b); XCTAssertFalse(t.switchedTo)
    }

    /// The field is still there on the first call and gone after it.
    func testFieldGoneAfterwards() {
        for second in [true, false] {
            var t = ArrivalTracker()
            t.appeared(field: a); t.disappeared(field: a, at: 5)
            if second { t.disappeared(field: nil, at: 5.4) } else { t.fieldGone() }
            t.appeared(field: a); XCTAssertFalse(t.switchedTo)
        }
    }

    func testNoFieldIsNeverASwitch() {
        var t = ArrivalTracker()
        t.appeared(field: nil); XCTAssertFalse(t.switchedTo)
        t.disappeared(field: nil, at: 3)
        t.appeared(field: nil); XCTAssertFalse(t.switchedTo)
    }

    func testHomeScreenIsNotASwitch() {
        for noticeFirst in [true, false] {
            var t = ArrivalTracker()
            t.appeared(field: a)
            if noticeFirst { t.appLeft(at: 5); t.disappeared(field: a, at: 5.1) }
            else { t.disappeared(field: a, at: 5); t.appLeft(at: 5.1) }
            XCTAssertNil(t.leftField)
            t.appeared(field: a); XCTAssertFalse(t.switchedTo)
        }
    }
}
