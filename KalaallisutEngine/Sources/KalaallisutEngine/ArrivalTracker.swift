import Foundation

/// How the keyboard came up: by the globe key, by tapping, or by itself
/// together with the app. iOS doesn't say. It matters for the room above the
/// keyboard (see RoomAbove).
///
/// What there is to go by, all of it measured in the iOS 27 simulator:
/// - The way ours leaves. When something takes its place, iOS takes the view
///   away without animation: another keyboard (the text field is still there)
///   or a number pad (it isn't). When it closes, the view goes with animation,
///   or iOS doesn't say so at all: swiped down, or an alert comes. Along with
///   the app, the app has become inactive first. Going straight to another
///   app, that one has even become active first, 0.4 s before.
/// - The app becomes active just after a keyboard that came back by itself:
///   at most 0.4 s, or 0.8 s when the phone is unlocked.
/// - This process then wakes 0.1 s before the keyboard comes. When an app
///   without the keyboard comes to the front, it often wakes for a moment too,
///   and that is some time before ours is opened by tapping.
/// - A text field keeps its id only as long as its app stays in front and no
///   other field is used.
/// - Any app opens the keyboard used last, whichever app that was in. So once
///   left for another one with the globe key, ours comes back the same way.
/// - Only some apps remember a keyboard for each chat, and those tell us which
///   (see `Field.remembered`). If it is another one, the globe key was pressed
///   just now. If it is ours, ours opened directly in this chat, or it was
///   left and came back while the chat stayed open.
/// - iOS pauses this process about a second after the app is left, and
///   otherwise 5.4 s after the view has gone. So without a pause the app has
///   stayed in front, with an early one it was left, and with a later one it
///   may have been. Some seconds long we may also be told that it is left.
/// - An app's own panel in place of the keyboard, stickers for example, looks
///   like the globe key, but this process then goes on.
/// - iOS makes our controller just before the keyboard comes up. When the app
///   closes the keyboard it is just coming back with (a notification opens
///   another chat, a link another page), ours is made but doesn't come up, or
///   only for a moment, and then the app becomes active without it.
public struct ArrivalTracker: Equatable, Sendable {
    public enum Arrival: Equatable, Sendable {
        /// Something else was up in its place before, in the same app.
        case switched(Between)
        /// Came back by itself, together with the app.
        case returned
        /// Probably so: only a first guess, until the app becomes active or not.
        case perhapsReturned
        /// Closed and opened again, and the app was in front all the time.
        case again
        /// Opened. The app may have been away since last time, or not.
        case opened
        /// Opened in an app that has come to the front since last time.
        case anew
    }

    /// The keyboard that was up in between.
    public enum Between: Equatable, Sendable {
        /// Or a number pad, an app's own panel, or the picture of ours that
        /// iOS shows while the app comes back.
        case letters
        case emoji
        /// The app may have been away since. Or the text now ends in an emoji
        /// that wasn't there before: that may come from the emoji keyboard, or
        /// by way of the letters.
        case unclear
    }

    /// The keyboard an app remembers for a text field, as some do for each
    /// chat. It isn't always brought up to date while the chat is open.
    public enum Remembered: Equatable, Sendable { case ours, another }

    /// The text field, as far as ours is told. Kept in memory only.
    public struct Field: Equatable, Sendable {
        /// New each time the app comes to the front or another field was used
        /// in between; nil when it is gone.
        public var id: UUID?
        /// What stands before the cursor.
        public var text: String?
        /// Its kind of keyboard, return key and so on: with the text, all there
        /// is to recognise a field by when the app comes back.
        public var traits: [Int?]
        /// nil: the app doesn't, so the keyboard used last comes up.
        public var remembered: Remembered?

        public init(id: UUID?, text: String? = nil, traits: [Int?] = [], remembered: Remembered? = nil) {
            self.id = id
            self.text = text
            self.traits = traits
            self.remembered = remembered
        }

        func looksLike(_ other: Field?) -> Bool { text == other?.text && traits == other?.traits }
    }

    /// `forPad`: for a number pad, a password field or an app's own panel. Ours
    /// is still the keyboard used last then. `forApp`: straight to another app,
    /// where no keyboard was up.
    private enum Left: Equatable, Sendable { case forAnother, forPad, closed, withApp, forApp }

    /// Longer ago than this, the app has probably been away since.
    static let longAgo: TimeInterval = 120
    /// Paused sooner than this after ours has gone, because the app was left.
    static let early: TimeInterval = 5
    /// Still not paused by then: it wasn't another keyboard.
    static let late: TimeInterval = 6.5
    /// Up for less than this, iOS may not have noted our height, which is what
    /// tells next time. In the simulator that takes up to 0.15 s.
    static let brief: TimeInterval = 0.3

    /// The field ours was left in for another keyboard, to be saved: iOS may
    /// end this process meanwhile.
    public var leftForAnother: UUID? { left == .forAnother ? fieldID : nil }
    public private(set) var arrival = Arrival.anew

    private var showing: ObjectIdentifier?
    /// The one that went last, and whether iOS has said how.
    private var gone: ObjectIdentifier?
    private var isGone = false
    /// The field typed in last, before it was gone.
    private var fieldID: UUID?
    private var left: Left?
    private var leftLook: Field?
    private var leftAt: TimeInterval = 0
    /// When was this process first paused after that? nil: not at all.
    private var pausedAt: TimeInterval? = 0
    private var paused: Bool { pausedAt != nil }
    /// And when did it go on after that pause?
    private var wokeAt: TimeInterval = 0
    private var aliveAt: TimeInterval = 0
    /// Were we told after that that the app is being left?
    private var resignedSince = false
    /// Is the app being typed in in front? The globe key only works then; a
    /// keyboard that goes away otherwise does so with the app.
    private var appActive = true
    /// Has the app neither become active nor inactive since ours came up?
    private var mayHaveReturned = false
    /// When did an app last become active while ours had been up for longer?
    private var otherActiveAt = -TimeInterval.infinity
    /// When did iOS make a keyboard to come back with the app?
    private var madeAt = -TimeInterval.infinity
    /// Was it closed as soon as it came back by itself?
    private var cutShort = false
    private var appearedAt: TimeInterval = 0

    /// `leftForAnother`: as saved when ours was last left.
    public init(leftForAnother: UUID? = nil) {
        guard let leftForAnother else { return }
        fieldID = leftForAnother
        left = .forAnother
        isGone = true
        pausedAt = Self.early
    }

    /// From viewDidLoad.
    public mutating func made(at now: TimeInterval) {
        if showing == nil, left == .withApp || left == nil { madeAt = now }
    }

    /// `keyboard`: the controller; there can be two for a moment, going
    /// straight from one app to another. `onlyEmojiElse`: the emoji keyboard
    /// is the only other one there is to switch to.
    public mutating func appeared(_ keyboard: ObjectIdentifier, field: Field, onlyEmojiElse: Bool = false,
                                  at now: TimeInterval) {
        alive(at: now)
        if let showing, showing != keyboard, !appActive {
            arrival = .perhapsReturned
        } else {
            // Never heard how it went: then nothing took its place.
            if left == .forAnother, !isGone, now - leftAt > 0.5 { left = .closed }
            let sameField = field.id != nil && field.id == fieldID
            let newEmoji = left == .forAnother && sameField && field.text?.last?.isEmoji == true
                && field.text != leftLook?.text
            let letters = Arrival.switched(newEmoji ? .unclear : .letters)
            let recently = now - leftAt < Self.longAgo
            arrival = switch left {
            // The globe key, just now, however ours was left before.
            case _ where field.remembered == .another: letters
            case .forAnother where onlyEmojiElse: .switched(.emoji)
            case .forAnother where sameField || stayed: letters
            case .forAnother where field.remembered == nil: leftEarly ? .switched(.unclear) : letters
            case .forPad where sameField || stayed: .switched(.letters)
            // Opened directly, and the app may have been away.
            case .forAnother, .forPad: recently ? .switched(.unclear) : .anew
            case .withApp where field.looksLike(leftLook) && !(paused && now - wokeAt > 0.8): .perhapsReturned
            case .withApp, .forApp: .anew
            case .closed where sameField || stayed: cutShort ? letters : .again
            case .closed where recently && !leftEarly: cutShort && now - leftAt < 30 ? .switched(.unclear) : .opened
            case .closed: .anew
            case nil: .anew
            }
        }
        left = nil
        leftLook = nil
        fieldID = field.id
        showing = keyboard
        appActive = true
        mayHaveReturned = true
        madeAt = -.infinity
        cutShort = false
        appearedAt = now
    }

    /// From viewWillDisappear, with the field as it is at that moment. When the
    /// keyboard closes, iOS calls that twice, the second time once it is out
    /// of sight.
    ///
    /// Going straight from one app to another, the keyboard in the new one
    /// comes up first and the old one leaves later.
    public mutating func disappeared(_ keyboard: ObjectIdentifier, field: Field, at now: TimeInterval) {
        if showing == keyboard {
            showing = nil
            gone = keyboard
            isGone = false
            left = if !appActive { .withApp }
                   else if field.id == nil { .closed }
                   else if now - otherActiveAt < 1 { .forApp }
                   else { .forAnother }
            if let id = field.id { fieldID = id }
            leftLook = field
            leftAt = now
            aliveAt = now
            pausedAt = nil
            resignedSince = false
            cutShort = now - appearedAt < Self.brief && (arrival == .returned || arrival == .perhapsReturned)
        } else if showing == nil, field.id == nil, left == .forPad || left == .forAnother {
            left = .closed
            alive(at: now)
        }
    }

    /// From viewDidDisappear. Without animation something took its place.
    public mutating func wentAway(_ keyboard: ObjectIdentifier, animated: Bool) {
        guard showing == nil, keyboard == gone, !isGone, left == .forAnother || left == .closed else { return }
        isGone = true
        if animated {
            left = .closed
        } else if left == .closed {
            left = .forPad
        }
    }

    /// The field typed in, which can change while the keyboard stays up. After
    /// coming back by itself the same field soon gets another id too.
    public mutating func typing(in id: UUID?) {
        if showing != nil {
            if let id { fieldID = id }
        } else if id == nil, left == .forAnother {
            left = isGone ? .forPad : .closed       // that panel closed; or ours was swiped down
        }
    }

    /// To be called ten times a second for some seconds after ours has gone.
    public mutating func alive(at now: TimeInterval) {
        if !paused, now - aliveAt > 0.35 {
            pausedAt = aliveAt
            wokeAt = now
        }
        if !paused, left == .forAnother, now - leftAt > Self.late { left = .forPad }
        aliveAt = now
    }

    /// Has the app surely been in front ever since ours has gone?
    private var stayed: Bool { !paused && !resignedSince }
    /// Or was it left within a few seconds?
    private var leftEarly: Bool { resignedSince || pausedAt.map { $0 - leftAt < Self.early } ?? false }

    public mutating func appResigned() {
        appActive = false
        mayHaveReturned = false
        if showing == nil { resignedSince = true }
    }

    /// Returns whether ours was about to come back with the app, which then
    /// closed it.
    @discardableResult
    public mutating func appActivated(at now: TimeInterval) -> Bool {
        defer {
            appActive = true
            mayHaveReturned = false
            madeAt = -.infinity
        }
        guard showing == nil else {
            if mayHaveReturned { arrival = .returned } else { otherActiveAt = now }
            return false
        }
        guard now - madeAt < 2 else { return false }
        left = .closed
        leftAt = now
        aliveAt = now
        pausedAt = nil
        resignedSince = false
        cutShort = true
        return true
    }

    /// The app went to the background. If ours has just left, that was why.
    public mutating func appLeft(at now: TimeInterval) {
        guard showing == nil, now - leftAt < 1, left == .forPad || left == .forAnother else { return }
        left = .withApp
    }

    /// To be called 1.2 s after the keyboard came up. If the app hasn't become
    /// active by now, it already was: ours didn't come up by itself.
    public mutating func settled() {
        if arrival == .perhapsReturned { arrival = .anew }
    }
}

extension ArrivalTracker {
    /// For the testers' height check: what an opening is judged by, in a few
    /// words. Of the text only whether it is the same as before.
    public func clues(for field: Field, at now: TimeInterval) -> String {
        var t = self
        t.alive(at: now)
        var words: [String] = []
        if showing != nil { words.append(appActive ? "another still up" : "another still up, app not active") }
        let how: String? = switch t.left {
        case .forAnother: "switched"
        case .forPad: "replaced"
        case .closed: "closed"
        case .withApp: "left with the app"
        case .forApp: "left for an app"
        case nil: nil
        }
        if let how {
            // After a new start of this process, only that it was switched.
            words.append(leftAt == 0 ? "\(how), new process" : String(format: "\(how) %.1f s ago", now - leftAt))
            if leftAt > 0, let paused = t.pausedAt {
                words.append(String(format: "paused after %.1f, woke %.1f s ago", paused - leftAt, now - t.wokeAt))
            }
        } else if showing == nil {
            words.append("first")
        }
        if resignedSince { words.append("app left") }
        if cutShort { words.append("cut short") }
        words.append(field.id == nil ? "no field" : field.id == fieldID ? "same field" : "other field")
        if t.left == .withApp { words.append(field.looksLike(leftLook) ? "looks the same" : "looks different") }
        switch field.remembered {
        case .ours: words.append("app remembers ours")
        case .another: words.append("app remembers another")
        case nil: break
        }
        return words.joined(separator: ", ")
    }
}

private extension Character {
    /// As the emoji keyboard types them; not the digits and signs that can
    /// also be shown as one.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first?.properties else { return false }
        return first.isEmojiPresentation || first.isEmoji && unicodeScalars.contains("\u{FE0F}")
    }
}
