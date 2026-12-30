import Foundation

/// Whether the keyboard came up by the globe key or opened straight away.
///
/// iOS 27 puts 17 pt of its own above a keyboard like ours after a switch from
/// another keyboard, and nothing when ours opens directly, without saying
/// which. The suggestion strip has to be 17 pt lower in the first case to stay
/// as tall as the system keyboard, and must not be in the second, where it
/// would look squeezed.
///
/// What does tell: iOS opens the keyboard that was used last. So if ours was
/// left for another keyboard, it can only come back by a switch. And when it
/// is left that way the text field is still there (it still has its id),
/// while on closing the field is gone.
public struct ArrivalTracker: Equatable, Sendable {
    /// Ours was left for another keyboard, not closed.
    public private(set) var leftForAnother: Bool
    /// The answer: this time the keyboard was switched to.
    public private(set) var switchedTo = false

    private var field: UUID?
    private var leftAt: TimeInterval?
    private var showing = false

    /// `leftForAnother`: as saved when the keyboard was last left, since iOS
    /// may have ended the process in between.
    public init(leftForAnother: Bool = false) { self.leftForAnother = leftForAnother }

    public mutating func appeared(field id: UUID?, at now: TimeInterval) {
        if leftForAnother {
            switchedTo = true
        } else if let id, id == field {
            // the same field again (back from the Home Screen): as it was
        } else if let leftAt, now - leftAt < 1 {
            // straight on to the next field, the keyboard never went down
        } else {
            switchedTo = false
        }
        field = id
        leftForAnother = false
        showing = true
    }

    /// `id`: the field's id at that moment, nil when it is gone. Only the
    /// first call after appearing counts; iOS repeats it.
    public mutating func disappeared(field id: UUID?, at now: TimeInterval) {
        guard showing else { return }
        showing = false
        leftAt = now
        leftForAnother = id != nil
    }

    /// The app went to the background with the keyboard up, which otherwise
    /// looks like a switch to another keyboard.
    public mutating func appLeft(at now: TimeInterval) {
        if showing || leftAt.map({ now - $0 < 1 }) == true { leftForAnother = false; showing = false }
    }
}
