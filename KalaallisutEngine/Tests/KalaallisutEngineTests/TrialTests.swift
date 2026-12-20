import XCTest
@testable import Entitlement

final class TrialTests: XCTestCase {
    private func days(_ n: Double) -> TimeInterval { n * 24 * 3600 }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testTrialEndIsSevenDaysLater() {
        XCTAssertEqual(Entitlement.trialEnd(startingAt: start), start.addingTimeInterval(days(7)))
    }

    func testTypesUntilTheSubscriptionEnds() {
        let end = start.addingTimeInterval(days(30))
        XCTAssertTrue(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: false, now: start))
        XCTAssertTrue(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: false, now: end.addingTimeInterval(-1)))
        XCTAssertFalse(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: false, now: end))
        XCTAssertFalse(Entitlement.canType(unlocked: false, subscribedUntil: nil, willRenew: false, now: start))
    }

    func testRenewingSubscriptionGetsGraceUntilTheAppRecordsIt() {
        let end = start.addingTimeInterval(days(30))
        let graceEnd = end.addingTimeInterval(days(Double(Entitlement.renewalGraceDays)))
        XCTAssertTrue(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: true, now: end))
        XCTAssertTrue(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: true, now: graceEnd.addingTimeInterval(-1)))
        XCTAssertFalse(Entitlement.canType(unlocked: false, subscribedUntil: end, willRenew: true, now: graceEnd))
    }

    func testTesterUnlockAlwaysTypes() {
        XCTAssertTrue(Entitlement.canType(unlocked: true, subscribedUntil: nil, willRenew: false, now: start))
        XCTAssertTrue(Entitlement.canType(unlocked: true, subscribedUntil: start, willRenew: false, now: start.addingTimeInterval(days(100))))
    }

    func testTrialDaysLeft() {
        let end = Entitlement.trialEnd(startingAt: start)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start), 7)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start.addingTimeInterval(days(0.5))), 7)
        XCTAssertEqual(Entitlement.trialDaysLeft(trialEnds: end, now: start.addingTimeInterval(days(6.5))), 1)
        XCTAssertNil(Entitlement.trialDaysLeft(trialEnds: end, now: end))
        XCTAssertNil(Entitlement.trialDaysLeft(trialEnds: nil, now: start))
    }
}
