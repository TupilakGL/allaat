import XCTest
@testable import KalaallisutEngine

final class RoomAboveTests: XCTestCase {
    /// Our full height without and with the number row, as in KeyMetrics, and
    /// what the simulator gave on that iPhone (iOS 27.0).
    private let phones = [
        (full: 253.0, withNumberRow: 305.5, nothing: 216.0, english: 226.0, numberPad: 227.0),   // 17e
        (full: 272.0, withNumberRow: 328.0, nothing: 224.0, english: 245.0, numberPad: 246.0),   // 18 Pro Max
    ]

    func testStartHeights() {
        for p in phones {
            func start(_ h: Double) -> RoomAbove.Start { .init(height: h, full: p.full, withNumberRow: p.withNumberRow) }
            XCTAssertEqual(start(p.nothing), .nothingBefore)
            XCTAssertEqual(start(p.english), .apples)
            XCTAssertEqual(start(p.numberPad), .apples)
            for full in [p.full, p.withNumberRow] {
                for room in RoomAbove.allCases {
                    XCTAssertEqual(start(full - room.lower), .ours(room))
                    // rounded to the screen's pixels
                    XCTAssertEqual(start(((full - room.lower) * 3).rounded() / 3), .ours(room))
                }
            }
            // sideways, also with the number row; the emoji keyboard; far off
            for h in [204.0, 244, 313, 100, 844] { XCTAssertEqual(start(h), .other, "\(h)") }
        }
    }

    /// Whatever heights come, also sideways ones: never a crash.
    func testAnyHeights() {
        for full in stride(from: 0.0, through: 500, by: 4) {
            for height in stride(from: -10.0, through: 1000, by: 7) {
                _ = RoomAbove.Start(height: height, full: full, withNumberRow: full + 40)
            }
        }
        XCTAssertEqual(RoomAbove.Start(height: 255, full: 204, withNumberRow: 244), .other)
    }

    private func find(_ arrival: ArrivalTracker.Arrival, _ start: RoomAbove.Start?, last: RoomAbove = .none) -> RoomAbove {
        RoomAbove.find(arrival, start: start, last: last)
    }
    private let openings: [ArrivalTracker.Arrival] = [.switched(.letters), .switched(.unclear), .perhapsReturned, .again, .opened, .anew]
    private let starts: [RoomAbove.Start?] = [.ours(.none), .ours(.there), .ours(.unknown), .nothingBefore, .apples, .other, nil]

    func testFirstTimeInAnApp() {
        for arrival in openings {
            XCTAssertEqual(find(arrival, .nothingBefore, last: .there), RoomAbove.none)
            XCTAssertEqual(find(arrival, .apples), .there)       // globe key, or from a number pad
        }
    }

    func testSwitchedTo() {
        for start in starts {
            // no keyboard before in this app: then it was opened after all
            XCTAssertEqual(find(.switched(.letters), start), start == .nothingBefore ? RoomAbove.none : .there)
            XCTAssertEqual(find(.switched(.emoji), start, last: .there), RoomAbove.none)
        }
        for before in RoomAbove.allCases { XCTAssertEqual(find(.switched(.unclear), .ours(before)), .unknown) }
    }

    func testCameBackByItself() {
        for start in starts {
            XCTAssertEqual(find(.returned, start), .there)
            XCTAssertEqual(find(.perhapsReturned, start), start == .nothingBefore ? RoomAbove.none : .there)
        }
    }

    /// The app has been away with the keyboard closed: gone, whatever it was.
    func testAppWasAway() {
        for before in RoomAbove.allCases { XCTAssertEqual(find(.anew, .ours(before), last: .there), RoomAbove.none) }
    }

    /// Closed and opened again: as it was in this app, whatever it was in another.
    func testOpenedAgain() {
        for before in RoomAbove.allCases {
            for last in RoomAbove.allCases { XCTAssertEqual(find(.again, .ours(before), last: last), before) }
            XCTAssertEqual(find(.again, .other, last: before), before)
        }
    }

    /// The app may have been away: gone, or as it was.
    func testOpenedPerhapsAfterBeingAway() {
        XCTAssertEqual(find(.opened, .ours(.none)), RoomAbove.none)
        XCTAssertEqual(find(.opened, .ours(.there)), .unknown)
        XCTAssertEqual(find(.opened, .ours(.unknown)), .unknown)
    }

    /// Before iOS has started the view: as last time.
    func testGuessBeforeTheStart() {
        for last in RoomAbove.allCases { XCTAssertEqual(find(.again, nil, last: last), last) }
        XCTAssertEqual(find(.perhapsReturned, nil), .there)
        XCTAssertEqual(find(.anew, nil, last: .there), RoomAbove.none)
    }

    func testVersionsWithTheBug() {
        func v(_ major: Int, _ minor: Int) -> OperatingSystemVersion { .init(majorVersion: major, minorVersion: minor, patchVersion: 1) }
        for old in [v(17, 0), v(18, 6)] { XCTAssertFalse(RoomAbove.isPossible(on: old, fixedIn: nil)) }
        for new in [v(26, 0), v(27, 0), v(27, 2), v(28, 0)] { XCTAssertTrue(RoomAbove.isPossible(on: new, fixedIn: nil)) }
        for (version, bug) in [(v(18, 5), false), (v(26, 9), true), (v(27, 2), true), (v(27, 3), false), (v(27, 4), false), (v(28, 0), false)] {
            XCTAssertEqual(RoomAbove.isPossible(on: version, fixedIn: (27, 3)), bug, "\(version)")
        }
    }
}
