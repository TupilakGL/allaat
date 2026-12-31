import XCTest
@testable import KalaallisutEngine

final class ArrivalTrackerTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()
    /// Two keyboard controllers.
    private let one = NSObject(), two = NSObject()
    private var k: ObjectIdentifier { ObjectIdentifier(one) }
    private var k2: ObjectIdentifier { ObjectIdentifier(two) }
    private func field(_ id: UUID?, _ text: String? = nil, _ traits: [Int?] = [],
                       remembered: ArrivalTracker.Remembered? = nil) -> ArrivalTracker.Field {
        .init(id: id, text: text, traits: traits, remembered: remembered)
    }

    /// Closed the way iOS does it, and this process running for `running` s more.
    private func close(_ t: inout ArrivalTracker, _ k: ObjectIdentifier, at now: TimeInterval, running: Double = 5.8) {
        t.typing(in: nil)
        t.disappeared(k, field: field(nil), at: now)
        for s in stride(from: 0.1, through: running, by: 0.1) {
            t.alive(at: now + s)
            guard abs(s - 0.4) < 0.01 else { continue }
            t.wentAway(k, animated: true)
            t.disappeared(k, field: field(nil), at: now + s)
        }
    }

    /// Something took its place: another keyboard or an app's own panel, or,
    /// with the field gone, a number pad.
    private func replace(_ t: inout ArrivalTracker, _ k: ObjectIdentifier, _ field: ArrivalTracker.Field,
                         at now: TimeInterval, running: Double = 5.4) {
        t.disappeared(k, field: field, at: now)
        t.wentAway(k, animated: false)
        run(&t, from: now, running)
    }

    private func run(_ t: inout ArrivalTracker, from now: TimeInterval, _ seconds: Double) {
        for s in stride(from: 0.1, through: seconds, by: 0.1) { t.alive(at: now + s) }
    }

    // MARK: Closed and opened again

    func testFirstTime() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        XCTAssertEqual(t.arrival, .anew)
    }

    /// Without a pause of this process the app has stayed in front, so any
    /// field will do.
    func testSoonAgain() {
        for id in [a, b] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            close(&t, k, at: 105, running: 3)
            t.appeared(k2, field: field(id), at: 108.2); XCTAssertEqual(t.arrival, .again)
        }
    }

    /// iOS paused this process some seconds after closing. Whether the app
    /// was left later on, nobody knows.
    func testAfterAPause() {
        for (later, other) in [(1.0, ArrivalTracker.Arrival.opened), (60, .opened), (600, .anew)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            close(&t, k, at: 105)
            // the same id: the app was never away
            var same = t
            same.appeared(k2, field: field(a), at: 111 + later); XCTAssertEqual(same.arrival, .again)
            t.appeared(k2, field: field(b), at: 111 + later); XCTAssertEqual(t.arrival, other)
        }
    }

    /// Paused sooner than that: the app was left. Also when it is opened
    /// again so soon that the pause is short.
    func testAppLeftSoonAfterClosing() {
        for running in [0.5, 1.5, 4.5] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            close(&t, k, at: 105, running: running)
            let back = 105 + running + 0.45
            t.alive(at: back); t.alive(at: back + 0.1)
            var late = t
            t.appeared(k, field: field(b), at: back + 0.2); XCTAssertEqual(t.arrival, .anew, "\(running)")
            // the first pause counts, not a later one
            late.alive(at: back + 20)
            late.appeared(k, field: field(b), at: back + 20.1); XCTAssertEqual(late.arrival, .anew, "\(running)")
        }
    }

    /// The same, with this process still running: we may be told so instead.
    func testToldThatTheAppIsLeft() {
        for (id, how) in [(a, ArrivalTracker.Arrival.again), (b, .anew)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            close(&t, k, at: 105, running: 1)
            t.appResigned()
            run(&t, from: 106, 1)
            t.appeared(k2, field: field(id), at: 107.1); XCTAssertEqual(t.arrival, how)
            // but not while ours is up: notifications pulled down and up again
            t.appResigned(); t.appActivated(at: 109)
            close(&t, k2, at: 111, running: 1)
            t.appeared(k, field: field(c), at: 112.1); XCTAssertEqual(t.arrival, .again)
        }
    }

    /// Another field while the keyboard stays up: that one counts.
    func testFieldChangesMeanwhile() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.typing(in: b); t.typing(in: nil)
        close(&t, k, at: 105)
        var other = t
        t.appeared(k, field: field(b), at: 130); XCTAssertEqual(t.arrival, .again)
        other.appeared(k, field: field(a), at: 130); XCTAssertEqual(other.arrival, .opened)
    }

    /// Swiped down over the page: the field is still there at the goodbye and
    /// goes just after it. In a chat screen iOS says more than on a plain page.
    func testSwipedDown() {
        for chatScreen in [false, true] {
            for remembered in [nil, ArrivalTracker.Remembered.ours] {
                func swiped(running: Double) -> ArrivalTracker {
                    var t = ArrivalTracker()
                    t.appeared(k, field: field(a, remembered: remembered), at: 100)
                    t.disappeared(k, field: field(a, remembered: remembered), at: 105)
                    if chatScreen { t.wentAway(k, animated: true) }
                    t.typing(in: nil)
                    XCTAssertNil(t.leftForAnother)
                    if chatScreen { t.disappeared(k, field: field(nil), at: 105.05) }
                    run(&t, from: 105, running)
                    return t
                }
                func opened(_ t: ArrivalTracker, _ id: UUID, at now: TimeInterval) -> ArrivalTracker.Arrival {
                    var t = t
                    t.appeared(k2, field: field(id, remembered: remembered), at: now)
                    return t.arrival
                }
                XCTAssertEqual(opened(swiped(running: 2), b, at: 107.1), .again)
                XCTAssertEqual(opened(swiped(running: 5.4), a, at: 160), .again)
                XCTAssertEqual(opened(swiped(running: 5.4), b, at: 160), .opened)
                // paused early: the app was left
                XCTAssertEqual(opened(swiped(running: 2), b, at: 160), .anew)
            }
        }
    }

    /// An alert comes: the field goes, then the keyboard, and iOS doesn't say
    /// how. Then it comes back, or up in the alert's own field at once.
    func testAlert() {
        for later in [0.16, 2.4] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            t.typing(in: nil)
            t.disappeared(k, field: field(nil), at: 105)
            run(&t, from: 105, later - 0.1)
            t.appeared(k2, field: field(b), at: 105 + later); XCTAssertEqual(t.arrival, .again)
        }
    }

    /// No word at all of how it went: nothing we know to have taken its place.
    func testNeverHeardHowItWent() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.disappeared(k, field: field(a), at: 105)
        run(&t, from: 105, 2)
        t.appeared(k2, field: field(b), at: 107.1); XCTAssertEqual(t.arrival, .again)
    }

    // MARK: Another keyboard in between

    func testSwitchAwayAndBack() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        replace(&t, k, field(a), at: 105, running: 3.9)
        t.appeared(k2, field: field(a), at: 109); XCTAssertEqual(t.arrival, .switched(.letters))
        replace(&t, k2, field(a), at: 111)
        t.appeared(k, field: field(a), at: 900); XCTAssertEqual(t.arrival, .switched(.letters))
        close(&t, k, at: 905, running: 2)
        t.appeared(k2, field: field(b), at: 907); XCTAssertEqual(t.arrival, .again)
    }

    /// iOS ended this process while the other keyboard was up.
    func testRemembersAcrossProcesses() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        replace(&t, k, field(a, "aap"), at: 105)
        XCTAssertEqual(t.leftForAnother, a)
        var later = ArrivalTracker(leftForAnother: t.leftForAnother)
        XCTAssertEqual(later.leftForAnother, a)
        later.appeared(k, field: field(a, "aap"), at: 200); XCTAssertEqual(later.arrival, .switched(.letters))
        // the text from before is not kept, so an emoji may be new or old
        later = ArrivalTracker(leftForAnother: t.leftForAnother)
        later.appeared(k, field: field(a, "aap 😀"), at: 200); XCTAssertEqual(later.arrival, .switched(.unclear))
        later = ArrivalTracker(leftForAnother: t.leftForAnother)
        later.appeared(k, field: field(b), at: 200); XCTAssertEqual(later.arrival, .switched(.letters))
    }

    /// In another field or app: iOS opened the other keyboard there too, so
    /// ours came by the globe key again.
    func testBackInAnotherField() {
        for (running, later) in [(0.9, 106.0), (5.4, 111), (5.4, 900)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            replace(&t, k, field(a, "aap"), at: 105, running: running)
            t.appeared(k, field: field(b, "aap 😀"), at: later); XCTAssertEqual(t.arrival, .switched(.letters))
        }
    }

    /// The app was left before we could tell another keyboard from the app's
    /// own panel. After a panel ours opens directly in the next app.
    func testAppLeftSoonAfterwards() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        replace(&t, k, field(a), at: 105, running: 2)
        t.appeared(k, field: field(b), at: 130); XCTAssertEqual(t.arrival, .switched(.unclear))
    }

    /// Stickers in place of the keyboard, in the app's own panel: this process
    /// goes on as long as that is up.
    func testPanel() {
        for running in [2.0, 12] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            replace(&t, k, field(a), at: 105, running: running)
            XCTAssertEqual(t.leftForAnother, running > 6.5 ? nil : a)
            var closed = t
            // the text before it is new, but not from the emoji keyboard
            t.appeared(k2, field: field(a, running > 6.5 ? "😀" : ""), at: 105.1 + running)
            XCTAssertEqual(t.arrival, .switched(.letters))
            // or the panel closes too, and ours is opened again
            closed.typing(in: nil)
            XCTAssertNil(closed.leftForAnother)
            var later = closed, muchLater = closed
            closed.appeared(k2, field: field(b), at: 105.1 + running); XCTAssertEqual(closed.arrival, .switched(.letters))
            // perhaps in another app
            later.appeared(k2, field: field(b), at: 160); XCTAssertEqual(later.arrival, .switched(.unclear))
            muchLater.appeared(k2, field: field(b), at: 900); XCTAssertEqual(muchLater.arrival, .anew)
        }
    }

    // MARK: Apps that remember a keyboard for each chat

    /// The chat still has the other keyboard, so the globe key was pressed
    /// just now, however ours was left before.
    func testGlobeKeyInAChat() {
        for later in [106.0, 120, 900] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(b, remembered: .another), at: 90); XCTAssertEqual(t.arrival, .switched(.letters))
            close(&t, k, at: 95, running: min(later - 95.1, 5.8))
            t.appeared(k, field: field(later < 200 ? a : b, "aap 😀", remembered: .another), at: later); XCTAssertEqual(t.arrival, .switched(.letters))
            replace(&t, k, field(a, "aap", remembered: .another), at: later + 5, running: 3.9)
            var emoji = t
            t.appeared(k, field: field(a, "aap", remembered: .another), at: later + 9); XCTAssertEqual(t.arrival, .switched(.letters))
            emoji.appeared(k, field: field(a, "aap 😀", remembered: .another), at: later + 9); XCTAssertEqual(emoji.arrival, .switched(.unclear))
        }
    }

    /// Ours was left with the globe key, and then opens directly in a chat
    /// that remembers it. The app may have been away in between.
    func testOpenedInAnotherChat() {
        for (later, how) in [(3.0, ArrivalTracker.Arrival.switched(.letters)), (20, .switched(.unclear)), (600, .anew)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a, remembered: .ours), at: 100)
            replace(&t, k, field(a, remembered: .ours), at: 105, running: min(later, 5.4))
            t.appeared(k, field: field(b, remembered: .ours), at: 105.1 + later); XCTAssertEqual(t.arrival, how)
        }
        var later = ArrivalTracker(leftForAnother: a)
        later.appeared(k, field: field(b, remembered: .ours), at: 5000); XCTAssertEqual(later.arrival, .anew)
    }

    /// Away and back in the same chat: some apps still say ours.
    func testAwayAndBackInAChat() {
        for (text, between) in [("aap", ArrivalTracker.Between.letters), ("aap 😀", .unclear)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a, remembered: .ours), at: 100)
            replace(&t, k, field(a, "aap", remembered: .ours), at: 105)
            t.appeared(k, field: field(a, text, remembered: .ours), at: 120); XCTAssertEqual(t.arrival, .switched(between))
        }
    }

    // MARK: Number pads and the emoji keyboard

    /// A number pad or a password field comes in our place: the field goes,
    /// but iOS doesn't say goodbye a second time. After a pause the app may
    /// have been away, and ours is then opened directly.
    func testNumberPad() {
        for (running, later, how) in [(3.0, 108.1, ArrivalTracker.Arrival.switched(.letters)),
                                      (1, 130, .switched(.unclear)), (5.4, 130, .switched(.unclear)), (5.4, 900, .anew)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            t.typing(in: nil)
            replace(&t, k, field(nil), at: 105, running: running)
            XCTAssertNil(t.leftForAnother)
            t.appeared(k, field: field(b), at: later); XCTAssertEqual(t.arrival, how)
        }
    }

    /// With only the emoji keyboard to switch to it doesn't matter where.
    func testOnlyEmojiElse() {
        for id in [a, b] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            replace(&t, k, field(a), at: 105)
            t.appeared(k, field: field(id), onlyEmojiElse: true, at: 120); XCTAssertEqual(t.arrival, .switched(.emoji))
        }
    }

    /// Closing, with the field still there the first time.
    func testFieldGoneAfterwards() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.disappeared(k, field: field(a), at: 105)
        t.disappeared(k, field: field(nil), at: 105.3)
        t.appeared(k, field: field(b), at: 105.6); XCTAssertEqual(t.arrival, .again)
    }

    /// Only an emoji that wasn't there before hints at the emoji keyboard.
    func testEmojiInBetween() {
        func back(_ before: String?, _ after: String?, onlyEmojiElse: Bool = false) -> ArrivalTracker.Arrival {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a, ""), at: 100)
            replace(&t, k, field(a, before), at: 105)
            t.appeared(k, field: field(a, after), onlyEmojiElse: onlyEmojiElse, at: 111)
            return t.arrival
        }
        for emoji in ["😀", "❤️", "🇬🇱", "👍🏽", "👨‍👩‍👧", "1️⃣"] {
            XCTAssertEqual(back("aap ", "aap " + emoji), .switched(.unclear), emoji)
            XCTAssertEqual(back(nil, emoji), .switched(.unclear), emoji)
            XCTAssertEqual(back("aap " + emoji, "aap " + emoji), .switched(.letters), emoji)
            XCTAssertEqual(back("aap", emoji + " hej"), .switched(.letters), emoji)
        }
        for end in ["1", "#", "©", "å", " ", "?"] {
            XCTAssertEqual(back("aap", "aap" + end), .switched(.letters), end)
        }
        XCTAssertEqual(back(nil, nil), .switched(.letters))
        XCTAssertEqual(back("aap", ""), .switched(.letters))
        XCTAssertEqual(back("aap", "aap", onlyEmojiElse: true), .switched(.emoji))
    }

    // MARK: Leaving the app with the keyboard up

    /// `resigns`: iOS usually says so before the keyboard goes.
    private func home(_ t: inout ArrivalTracker, _ k: ObjectIdentifier, _ f: ArrivalTracker.Field, at now: TimeInterval, resigns: Bool = true) {
        if resigns { t.appResigned() }
        t.disappeared(k, field: f, at: now)
        t.wentAway(k, animated: false)
        t.appLeft(at: now + 0.1)
    }

    /// Back in the app, and the keyboard with it. The text is still the same,
    /// the field's id isn't.
    func testComesBackByItself() {
        for resigns in [true, false] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            home(&t, k, field(a, "aap", [0, 7]), at: 105, resigns: resigns)
            XCTAssertNil(t.leftForAnother)
            t.appeared(k, field: field(b, "aap", [0, 7]), at: 300); XCTAssertEqual(t.arrival, .perhapsReturned)
            t.appActivated(at: 300.2); t.settled(); XCTAssertEqual(t.arrival, .returned)
            // and the globe key counts again
            replace(&t, k, field(b), at: 310, running: 1.9)
            t.appeared(k, field: field(b), at: 312); XCTAssertEqual(t.arrival, .switched(.letters))
        }
    }

    /// It is about to come back by itself, but the app closes it: a
    /// notification opened another chat, or a link another page. Then it is
    /// opened there. iOS doesn't always let ours come up in between.
    private func cutShort(_ how: Int, at now: TimeInterval) -> ArrivalTracker {
        var t = ArrivalTracker()
        t.made(at: 99.9)
        t.appeared(k, field: field(a), at: 100)
        home(&t, k, field(a, "aap", [0, 7]), at: 105)
        t.made(at: now - 0.4)
        guard how > 0 else {                                    // not at all
            XCTAssertTrue(t.appActivated(at: now - 0.2))
            return t
        }
        t.appeared(k2, field: field(b, "aap", [0, 7]), at: now - 0.35)
        if how == 1 { XCTAssertFalse(t.appActivated(at: now - 0.3)) }    // active first, then closed
        t.disappeared(k2, field: field(how == 3 ? b : nil, "aap", [0, 7]), at: now - 0.1)
        t.typing(in: nil)
        if how > 1 { XCTAssertFalse(t.appActivated(at: now - 0.05)) }
        t.wentAway(k2, animated: true)
        t.disappeared(k2, field: field(nil), at: now)
        return t
    }

    func testClosedAsItCameBack() {
        for how in 0...3 {
            for (running, later, then) in [(2.0, 2.1, ArrivalTracker.Arrival.switched(.letters)), (5.6, 20, .switched(.unclear)),
                                           (5.6, 60, .opened), (5.6, 600, .anew), (2, 20, .anew)] {
                var t = cutShort(how, at: 300)
                run(&t, from: 300, running)
                t.made(at: 299.9 + later)
                t.appeared(k, field: field(c), at: 300 + later); XCTAssertEqual(t.arrival, then, "\(how) \(later)")
                // and from there on as usual
                close(&t, k, at: 305 + later, running: 2)
                t.appeared(k2, field: field(c), at: 307.1 + later); XCTAssertEqual(t.arrival, .again)
            }
            // left at once, and opened in another app
            var t = cutShort(how, at: 300)
            run(&t, from: 300, 1); t.appResigned(); run(&t, from: 301, 1); t.appActivated(at: 302.05)
            t.made(at: 303); t.alive(at: 303)
            t.appeared(k, field: field(c), at: 303.05); XCTAssertEqual(t.arrival, .anew)
        }
    }

    /// The same when iOS had ended this process meanwhile.
    func testClosedAsItCameBackInANewProcess() {
        var t = ArrivalTracker()
        t.made(at: 300)
        XCTAssertTrue(t.appActivated(at: 300.2))
        run(&t, from: 300.2, 1.8)
        t.appeared(k, field: field(a), at: 302.05); XCTAssertEqual(t.arrival, .switched(.letters))
    }

    /// Up for a little longer: iOS has taken over our height, and that tells.
    func testClosedAfterItCameBack() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        home(&t, k, field(a, "aap"), at: 105)
        t.made(at: 299.9)
        t.appeared(k2, field: field(b, "aap"), at: 300); XCTAssertFalse(t.appActivated(at: 300.3))
        close(&t, k2, at: 300.5, running: 2)
        t.made(at: 302.5)
        t.appeared(k, field: field(c), at: 302.55); XCTAssertEqual(t.arrival, .again)
    }

    /// Made just before it is opened by tapping: nothing came back.
    func testMadeForAnotherApp() {
        for active in [120.0, 126] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            home(&t, k, field(a, "aap"), at: 105)
            XCTAssertFalse(t.appActivated(at: active))                   // an app without the keyboard
            t.made(at: 130); t.appeared(k2, field: field(b), at: 130.1); XCTAssertEqual(t.arrival, .anew)
        }
        // made long before some app becomes active: no telling what for
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        home(&t, k, field(a, "aap"), at: 105)
        t.made(at: 120)
        XCTAssertFalse(t.appActivated(at: 126))
        t.appeared(k2, field: field(b), at: 128); XCTAssertEqual(t.arrival, .anew)
    }

    /// The keyboard was left with one app, and is then opened by tapping in
    /// another one. That one was already active, so no message comes.
    func testOpenedInAnotherAppInstead() {
        for (other, guess) in [(field(b, "", [3, 1]), ArrivalTracker.Arrival.anew), (field(b, "aap", [0, 7]), .perhapsReturned)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            home(&t, k, field(a, "aap", [0, 7]), at: 105)
            t.appeared(k, field: other, at: 110); XCTAssertEqual(t.arrival, guess)
            var active = t
            t.settled(); XCTAssertEqual(t.arrival, .anew)
            // unless the message comes: then it did come back by itself
            active.appActivated(at: 110.3); XCTAssertEqual(active.arrival, .returned)
        }
    }

    /// The same, but this process woke for a moment when that app came to the
    /// front. When ours comes back by itself, it wakes just before.
    func testWokenByAnotherApp() {
        for (woken, how) in [(2.0, ArrivalTracker.Arrival.anew), (0.15, .perhapsReturned)] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            home(&t, k, field(a, "aap", [0, 7]), at: 105)
            run(&t, from: 105, 1)
            t.alive(at: 130)
            t.appeared(k, field: field(b, "aap", [0, 7]), at: 130 + woken); XCTAssertEqual(t.arrival, how)
            t.appActivated(at: 130.3 + woken); XCTAssertEqual(t.arrival, .returned)
        }
    }

    /// Straight to an app where the keyboard is closed: that app becomes active
    /// before ours leaves the old one. Then ours is opened there by tapping.
    func testStraightToAnAppWithoutTheKeyboard() {
        for later in [0.5, 30] {
            var t = ArrivalTracker()
            t.appeared(k, field: field(a), at: 100)
            t.appResigned()
            t.appActivated(at: 105)
            XCTAssertEqual(t.arrival, .anew)
            replace(&t, k, field(a), at: 105.4, running: min(later, 3))
            XCTAssertNil(t.leftForAnother)
            t.appeared(k2, field: field(b), at: 105.4 + later); XCTAssertEqual(t.arrival, .anew)
            // or straight back, and there it comes by itself
            t.appActivated(at: 105.7 + later); XCTAssertEqual(t.arrival, .returned)
        }
    }

    /// Straight from one app to another, both with the keyboard up: the new
    /// keyboard comes first, the old one leaves 0.7 s later.
    func testStraightToAnotherApp() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.appResigned()
        t.appeared(k2, field: field(b), at: 105); XCTAssertEqual(t.arrival, .perhapsReturned)
        t.appActivated(at: 105.4); XCTAssertEqual(t.arrival, .returned)
        t.disappeared(k, field: field(a), at: 105.7); t.appLeft(at: 105.71)
        t.wentAway(k, animated: false); t.typing(in: nil)
        t.disappeared(k, field: field(nil), at: 105.72)
        XCTAssertNil(t.leftForAnother)
        t.settled(); XCTAssertEqual(t.arrival, .returned)
        // the globe key in the new app, and back
        replace(&t, k2, field(b), at: 109, running: 1.9)
        XCTAssertEqual(t.leftForAnother, b)
        t.appeared(k, field: field(b), at: 111); XCTAssertEqual(t.arrival, .switched(.letters))
    }

    /// Closed in one app; another one still had it up.
    func testClosedAndThenByItself() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        close(&t, k, at: 105, running: 2)
        t.appeared(k2, field: field(b), at: 107); XCTAssertEqual(t.arrival, .again)
        t.appActivated(at: 107.2); XCTAssertEqual(t.arrival, .returned)
    }

    /// Notifications pulled down and up again: ours never left.
    func testAppInactiveForAMoment() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a), at: 100)
        t.appResigned(); t.appActivated(at: 103)
        XCTAssertEqual(t.arrival, .anew)
        replace(&t, k, field(a), at: 105, running: 1.9)
        t.appeared(k, field: field(a), at: 107); XCTAssertEqual(t.arrival, .switched(.letters))
    }

    /// Closed and then home at once: that was not leaving with it, so it
    /// won't come back by itself.
    func testHomeJustAfterClosing() {
        var t = ArrivalTracker()
        t.appeared(k, field: field(a, "aap"), at: 100)
        close(&t, k, at: 105, running: 0.5)
        t.appLeft(at: 105.6)
        t.appeared(k, field: field(b), at: 110); XCTAssertEqual(t.arrival, .anew)
    }
}
