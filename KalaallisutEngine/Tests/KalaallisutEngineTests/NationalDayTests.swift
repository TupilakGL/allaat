import XCTest
@testable import Entitlement

/// The flag theme on 21 June (Ullortuneq), and the chosen theme otherwise.
final class NationalDayTests: XCTestCase {
    private func day(_ m: Int, _ d: Int, hour: Int = 12, tz: String = "America/Nuuk") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: 2027, month: m, day: d, hour: hour))!, cal)
    }

    func testFlagOnNationalDay() {
        let (d, c) = day(6, 21)
        XCTAssertEqual(KeyboardSettings.activeTheme(chosen: "glow", nationalDay: true, now: d, calendar: c), "erfalasorput")
    }

    func testChosenThemeOtherDays() {
        for (m, dd) in [(6, 20), (6, 22), (1, 1), (12, 24)] {
            let (d, c) = day(m, dd)
            XCTAssertEqual(KeyboardSettings.activeTheme(chosen: "glow", nationalDay: true, now: d, calendar: c), "glow")
        }
    }

    func testSwitchOff() {
        let (d, c) = day(6, 21)
        XCTAssertEqual(KeyboardSettings.activeTheme(chosen: "ios", nationalDay: false, now: d, calendar: c), "ios")
    }

    func testWholeDayInOwnTimeZone() {
        for h in [0, 23] {
            let (d, c) = day(6, 21, hour: h)
            XCTAssertEqual(KeyboardSettings.activeTheme(chosen: "ios", nationalDay: true, now: d, calendar: c), "erfalasorput")
        }
    }
}
