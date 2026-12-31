import Foundation

/// Whether iOS has put 17 pt of its own above the keyboard. The suggestion
/// strip is then that much lower, so that the keyboard stays as tall as Apple's.
///
/// It is an iOS bug, reported from iOS 26 on and still there in iOS 27
/// (developer.apple.com/forums/thread/843093). Apple's letter keyboards have
/// 17 pt of room at the top. iOS leaves that room above a keyboard like ours
/// when it takes the place of something that is still up:
/// - one of Apple's letter keyboards, a number pad or an app's own panel, such
///   as stickers (not the emoji keyboard, which takes the room away again);
/// - its own picture, when it comes back by itself together with an app that
///   was left with the keyboard up, even if the app closes it again at once.
/// There it stays, also when the keyboard is closed and opened again, until
/// the app has been away with the keyboard closed.
///
/// The room belongs to the app being typed in. Nothing we are told or can
/// measure says directly whether it is there, so it is worked out from how
/// the keyboard came up (see `ArrivalTracker`) and from the height iOS starts
/// our view at, before it uses the one we ask for (see `Start`).
///
/// Known to be missed:
/// - The room is there, and the strip has its full height: an app that opens
///   the keyboard at the very moment it starts; the keyboard coming back with
///   the app after iOS had ended this process; a number pad or password field
///   opened after ours was closed; one of Apple's keyboards in the chat before,
///   where an app remembers a keyboard for each.
/// - The strip is halfway: after more than five seconds without ours, in
///   another field than before; or when the app was left soon after a switch.
/// - The room is gone, and the strip is low: the emoji keyboard, opened and
///   left without typing one; an app that was left for less than a second or
///   two, just after its keyboard was closed; and for a second, going quickly
///   to a field in another app that looks exactly the same.
///
/// Measured in the iOS 27.0 simulator, iPhone 17e and 18 Pro Max. Upright
/// only: sideways there is never any room.
public enum RoomAbove: CaseIterable, Sendable {
    case none, there, unknown

    /// How much lower the suggestion strip is. When we can't know: halfway,
    /// so that it is never far too high or too low. All three are different,
    /// which is how `Start` can tell them apart afterwards.
    public var lower: Double {
        switch self {
        case .none: 0
        case .there: 17
        case .unknown: 8
        }
    }

    /// The first iOS without the bug, for example (27, 3). Fill it in when
    /// Apple has fixed it: from there on the strip always has its full height.
    static let fixedIn: (major: Int, minor: Int)? = nil

    /// Does this iOS have the bug?
    public static func isPossible(on v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        isPossible(on: v, fixedIn: fixedIn)
    }

    static func isPossible(on v: OperatingSystemVersion, fixedIn: (major: Int, minor: Int)?) -> Bool {
        guard v.majorVersion >= 26 else { return false }
        guard let fixedIn else { return true }
        return (v.majorVersion, v.minorVersion) < fixedIn
    }

    /// What the height iOS starts our view at tells.
    public enum Start: Equatable, Sendable {
        /// Ours was this high last time in this app: what we found then.
        case ours(RoomAbove)
        /// The first time in this app, and no keyboard was up.
        case nothingBefore
        /// The first time in this app, taking over from one of Apple's.
        case apples
        case other

        /// `full`: our own height with a full strip; `withNumberRow`: the same
        /// with the number row, which may have been switched since. All of
        /// them upright.
        public init(height: Double, full: Double, withNumberRow: Double) {
            for h in [full, withNumberRow] {
                if let room = RoomAbove.allCases.first(where: { abs(h - $0.lower - height) < 0.4 }) {
                    self = .ours(room)
                    return
                }
            }
            // Apple's are as high as ours. Their suggestions (44 pt) don't
            // count in this height, the room above does. A number pad is 1 pt
            // higher, the standard height at least 10 pt lower.
            let above = height - (full - 44 + 17)
            self = if above > -1, above < 4 { .apples }
                   else if above < -5, height >= 210 { .nothingBefore }
                   else { .other }
        }
    }

    /// `start`: nil as long as iOS hasn't started the view. `last`: what was
    /// found the time before, in whichever app; until then the best guess.
    public static func find(_ arrival: ArrivalTracker.Arrival, start: Start?, last: RoomAbove) -> RoomAbove {
        switch (arrival, start ?? .ours(last)) {
        case (.returned, _): .there
        case (_, .nothingBefore), (.switched(.emoji), _): .none
        case (.switched(.letters), _), (.perhapsReturned, _), (_, .apples): .there
        case (.anew, _): .none
        case (.again, .ours(let before)): before
        case (.again, _): last                  // opened sideways, then turned upright
        case (.opened, .ours(.none)): .none
        case (.opened, _), (.switched(.unclear), _): .unknown
        }
    }
}
