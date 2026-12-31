import XCTest
@testable import KalaallisutEngine
@testable import Entitlement

final class OpeningNotesTests: XCTestCase {
    private let k = ObjectIdentifier(NSObject.self), k2 = ObjectIdentifier(NSString.self)
    private let a = UUID(), b = UUID()

    private func lines(_ n: inout OpeningNotes) -> [String] {
        n.entry(sizes: "asked 272, got 272, start 255").components(separatedBy: "\n")
    }

    /// Closed, then opened again: the events count from the opening.
    func testEntry() {
        var n = OpeningNotes()
        XCTAssertFalse(n.isNew)
        n.note("down", at: 100)
        n.note("out~", at: 100.4)
        n.note("made", at: 114.15)
        n.opened("closed 14.2 s ago, other field", at: 114.2)
        n.chose(.none, .opened, at: 114.2)
        n.chose(.none, .opened, at: 114.25)             // the same: not again
        n.note("active", at: 114.41)
        n.chose(.there, .returned, at: 114.41)
        XCTAssertTrue(n.isNew); XCTAssertFalse(n.isWritten)
        let l = lines(&n)
        XCTAssertEqual(l.count, 3)
        XCTAssertNotNil(l[0].range(of: #"^\d\d\.\d\d \d\d:\d\d:\d\d\.\d  36 returned$"#, options: .regularExpression), l[0])
        XCTAssertEqual(l[1], "asked 272, got 272, start 255 · closed 14.2 s ago, other field")
        XCTAssertEqual(l[2], "-14.2 down  -13.8 out~  -0.05 made  +0.00 up  +0.00 =53 opened  +0.21 active  +0.21 =36 returned")
        XCTAssertFalse(n.isNew); XCTAssertTrue(n.isWritten)
    }

    /// Only a change of the height or how it came up is worth writing again.
    func testWrittenAgain() {
        var n = OpeningNotes()
        n.opened("first", at: 10)
        n.chose(.none, .anew, at: 10)
        let first = lines(&n)[0]
        n.note("resign", at: 12)
        n.chose(.none, .anew, at: 12)
        XCTAssertFalse(n.isNew)
        n.chose(.unknown, .opened, at: 13)
        XCTAssertTrue(n.isNew); XCTAssertTrue(n.isWritten)
        XCTAssertEqual(lines(&n)[0], first.replacingOccurrences(of: "53 anew", with: "45 opened"))
        n.opened("closed", at: 20)
        XCTAssertTrue(n.isNew); XCTAssertFalse(n.isWritten)
    }

    func testOnlyTheLastEvents() {
        var n = OpeningNotes()
        for i in 0..<100 { n.note("e\(i)", at: Double(i)) }
        n.opened("closed", at: 100)
        let events = lines(&n)[2].components(separatedBy: "  ")
        XCTAssertEqual(events.count, OpeningNotes.most)
        XCTAssertEqual(events.last, "+0.00 up")
        XCTAssertEqual(events.first, "-19.0 e81")
    }

    /// The one before that has its own entry in the list.
    func testFromTheOpeningBefore() {
        var n = OpeningNotes()
        for i in 1...3 {
            n.note("made", at: Double(10 * i) - 1)
            n.opened("closed", at: Double(10 * i))
            n.note("down", at: Double(10 * i) + 2)
        }
        XCTAssertEqual(lines(&n)[2], "-10.0 up  -8.00 down  -1.00 made  +0.00 up  +2.00 down")
    }

    func testFieldOnlyWhenItChanges() {
        var n = OpeningNotes()
        n.opened("first", at: 1)
        for (id, now) in [(a, 1.1), (a, 1.2), (b, 1.3), (b, 1.4), (nil, 1.5), (nil, 1.6)] as [(UUID?, Double)] { n.typing(in: id, at: now) }
        XCTAssertEqual(lines(&n)[2], "+0.00 up  +0.10 field  +0.30 field  +0.50 no field")
    }

    func testSeconds() {
        XCTAssertEqual([0, 0.214, -5.4, -14.23, -3600].map(OpeningNotes.seconds), ["+0.00", "+0.21", "-5.40", "-14.2", "-3600"])
    }

    // MARK: What it is judged by

    private func field(_ id: UUID?, _ text: String? = nil, remembered: ArrivalTracker.Remembered? = nil) -> ArrivalTracker.Field {
        .init(id: id, text: text, traits: [], remembered: remembered)
    }

    func testClues() {
        var t = ArrivalTracker()
        XCTAssertEqual(t.clues(for: field(a), at: 100), "first, other field")
        t.appeared(k, field: field(a), at: 100)
        t.disappeared(k, field: field(nil), at: 105)
        for s in stride(from: 0.1, through: 5.4, by: 0.1) { t.alive(at: 105 + s) }
        t.wentAway(k, animated: true)
        XCTAssertEqual(t.clues(for: field(a), at: 120), "closed 15.0 s ago, paused after 5.4, woke 0.0 s ago, same field")
        XCTAssertEqual(t.clues(for: field(nil, remembered: .another), at: 110.5),
                       "closed 5.5 s ago, no field, app remembers another")
        // straight to another app: the old one is still there
        t.appeared(k, field: field(a), at: 121)
        t.appResigned()
        XCTAssertEqual(t.clues(for: field(b), at: 122), "another still up, app not active, other field")
    }

    func testCluesAfterThisProcessWasEnded() {
        let t = ArrivalTracker(leftForAnother: a)
        XCTAssertEqual(t.clues(for: field(a), at: 50), "switched, new process, same field")
    }

    /// Asking changes nothing.
    func testCluesLeaveTheTrackerAlone() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.disappeared(k, field: field(a), at: 105)
        t.wentAway(k, animated: false)
        let before = t
        _ = t.clues(for: field(b), at: 200)
        XCTAssertEqual(t, before)
    }

    /// Never what was typed.
    func testNothingOfTheText() {
        var t = ArrivalTracker()
        for text in ["Kunngissaq 1234", "😀"] {
            t.appeared(k, field: field(a, text), at: 100)
            t.appResigned()
            t.disappeared(k, field: field(a, text), at: 105)
            for other in [text, text + "x", nil] {
                for id in [a, b] {
                    let clues = t.clues(for: field(id, other), at: 106)
                    XCTAssertFalse(clues.contains(text), clues)
                    XCTAssertTrue(clues.allSatisfy { $0.isASCII }, clues)
                    XCTAssertTrue(clues.contains(other == text ? "looks the same" : "looks different"), clues)
                }
            }
            t.appActivated(at: 107)
        }
    }

    // MARK: The list the app shows

    func testList() {
        func entry(_ time: String, _ rest: String) -> String { "31.12 14:03:\(time)  \(rest)\nmore" }
        var list = KeyboardDiagnostics.adding(entry("22.4", "53 anew"), to: [])
        list = KeyboardDiagnostics.adding(entry("29.1", "53 again"), to: list)
        list = KeyboardDiagnostics.adding(entry("29.1", "36 returned"), to: list)       // written again
        XCTAssertEqual(list, [entry("29.1", "36 returned"), entry("22.4", "53 anew")])
        for i in 0..<50 { list = KeyboardDiagnostics.adding(entry("\(10 + i).0", "53 again"), to: list) }
        XCTAssertEqual(list.count, 30)
        XCTAssertEqual(list.first, entry("59.0", "53 again"))
    }
}
