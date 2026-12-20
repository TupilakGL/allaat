import XCTest
@testable import Entitlement

/// The 7-day free trial: when the keyboard types, and the days shown.
final class TrialTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ d: Double) -> TimeInterval { d * 24 * 3600 }

    func testTrialLastsSevenDays() {
        XCTAssertEqual(Entitlement.trialEnd(startingAt: start), start.addingTimeInterval(days(7)))
    }

    func testTypesDuringTrialOnly() {
        let end = Entitlement.trialEnd(startingAt: start)
        XCTAssertTrue(Entitlement.canType(unlocked: false, trialEnds: end, now: start))
        XCTAssertTrue(Entitlement.canType(unlocked: false, trialEnds: end, now: end.addingTimeInterval(-1)))
        XCTAssertFalse(Entitlement.canType(unlocked: false, trialEnds: end, now: end))
        XCTAssertFalse(Entitlement.canType(unlocked: false, trialEnds: nil, now: start))
    }

    func testBoughtAlwaysTypes() {
        let end = Entitlement.trialEnd(startingAt: start)
        XCTAssertTrue(Entitlement.canType(unlocked: true, trialEnds: end, now: end.addingTimeInterval(days(100))))
        XCTAssertTrue(Entitlement.canType(unlocked: true, trialEnds: nil, now: start))
    }

    func testDaysLeft() {
        let end = Entitlement.trialEnd(startingAt: start)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start), 7)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start.addingTimeInterval(days(0.5))), 7)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start.addingTimeInterval(days(6.5))), 1)
        XCTAssertNil(Entitlement.trialDaysLeft(trialEnds: end, now: end))
        XCTAssertNil(Entitlement.trialDaysLeft(trialEnds: nil, now: start))
    }
}
