import Foundation

/// Whether the keyboard came up by the globe key or opened straight away.
///
/// iOS 27 puts 17 pt of its own above a keyboard like ours after a switch from
/// another keyboard, and usually nothing when ours opens directly, without
/// saying which. The suggestion strip has to be 17 pt lower in the first case
/// to stay as tall as the system keyboard, and must not be in the second,
/// where it looks squeezed.
///
/// A squeezed strip is the worse mistake, so this says "switched" only when it
/// is certain: ours was left while the text field was still there, and is back
/// in that same field. A field gets a new id each time it opens. (Build 37
/// took any return after leaving for another keyboard for a switch; on a real
/// iPhone the strip was still too low at times.)
public struct ArrivalTracker: Equatable, Sendable {
    /// The field ours was left in for another keyboard; nil when it was closed.
    public private(set) var leftField: UUID?
    /// The answer: this time the keyboard was switched to.
    public private(set) var switchedTo = false

    private var leftAt: TimeInterval?
    private var showing = false

    /// `leftField`: as saved when the keyboard was last left, since iOS may
    /// have ended the process in between.
    public init(leftField: UUID? = nil) { self.leftField = leftField }

    public mutating func appeared(field id: UUID?) {
        switchedTo = id != nil && id == leftField
        leftField = nil
        showing = true
    }

    /// `id`: the field's id at that moment, nil when it is gone. iOS can call
    /// this more than once; the field may be gone only the second time.
    public mutating func disappeared(field id: UUID?, at now: TimeInterval) {
        if showing {
            leftField = id
            leftAt = now
        } else if id == nil {
            leftField = nil
        }
        showing = false
    }

    /// The field went away: the keyboard is closing, whatever comes later.
    public mutating func fieldGone() { leftField = nil }

    /// The app went to the background with the keyboard up, which otherwise
    /// looks like a switch to another keyboard.
    public mutating func appLeft(at now: TimeInterval) {
        if showing || leftAt.map({ now - $0 < 1 }) == true { leftField = nil }
        showing = false
    }
}
