import XCTest
@testable import KalaallisutEngine

final class ArrivalTrackerTests: XCTestCase {
    private let a = UUID(), b = UUID()

    func testOpensDirectly() {
        var t = ArrivalTracker()
        t.appeared(field: a, at: 0); XCTAssertFalse(t.switchedTo)
        t.disappeared(field: nil, at: 5); t.disappeared(field: nil, at: 5.4)
        t.appeared(field: b, at: 20); XCTAssertFalse(t.switchedTo)
    }

    func testSwitchAwayAndBack() {
        var t = ArrivalTracker()
        t.appeared(field: a, at: 0)
        t.disappeared(field: a, at: 5); XCTAssertTrue(t.leftForAnother)
        t.appeared(field: a, at: 9); XCTAssertTrue(t.switchedTo)
        // closed, then opened again: directly
        t.disappeared(field: nil, at: 12)
        t.appeared(field: b, at: 30); XCTAssertFalse(t.switchedTo)
    }

    /// Left for Apple's keyboard, process ended, switched back in another app.
    func testRemembersAcrossProcesses() {
        var t = ArrivalTracker()
        t.appeared(field: a, at: 0); t.disappeared(field: a, at: 5)
        var later = ArrivalTracker(leftForAnother: t.leftForAnother)
        later.appeared(field: b, at: 1); XCTAssertTrue(later.switchedTo)
    }

    func testHomeScreenIsNotASwitch() {
        for noticeFirst in [true, false] {
            var t = ArrivalTracker()
            t.appeared(field: a, at: 0)
            if noticeFirst { t.appLeft(at: 5); t.disappeared(field: a, at: 5.1) }
            else { t.disappeared(field: a, at: 5); t.appLeft(at: 5.1) }
            XCTAssertFalse(t.leftForAnother)
            t.appeared(field: b, at: 60); XCTAssertFalse(t.switchedTo)
        }
    }

    func testBackFromHomeKeepsTheHeight() {
        var t = ArrivalTracker()
        t.appeared(field: a, at: 0); t.disappeared(field: a, at: 3)
        t.appeared(field: a, at: 6); XCTAssertTrue(t.switchedTo)
        t.disappeared(field: a, at: 9); t.appLeft(at: 9.2)
        t.appeared(field: a, at: 60); XCTAssertTrue(t.switchedTo)
    }

    func testNextFieldKeepsTheHeight() {
        var t = ArrivalTracker(leftForAnother: true)
        t.appeared(field: a, at: 0)
        t.disappeared(field: nil, at: 5)
        t.appeared(field: b, at: 5.2); XCTAssertTrue(t.switchedTo)
    }

    /// Leaving the app later, from the other keyboard, changes nothing.
    func testAppLeftFromTheOtherKeyboard() {
        var t = ArrivalTracker()
        t.appeared(field: a, at: 0); t.disappeared(field: a, at: 5)
        t.appLeft(at: 40); XCTAssertTrue(t.leftForAnother)
    }
}
