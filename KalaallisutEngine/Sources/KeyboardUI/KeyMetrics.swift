#if canImport(UIKit)
import UIKit

/// The keyboard's sizes. On iPhone they are Apple's own keyboard's, measured
/// from full-resolution screenshots of iOS 27 (iPhone 17e, 18 Pro, Air and
/// 18 Pro Max, upright and sideways), so that nothing moves when the globe
/// key switches between the two.
public struct KeyMetrics: Equatable, Sendable {
    /// The suggestion strip, down to where the first row's touch area starts.
    var strip: CGFloat
    /// From one row to the next.
    var row: CGFloat
    /// Room under the last row; less than 0 where its touch area (never a
    /// key face) runs past the keyboard's edge.
    var below: CGFloat
    /// Room at the sides, outside the key grid.
    var side: CGFloat
    /// How far a key's face sits inside its touch area.
    var face: CGSize

    func height(rows: Int) -> CGFloat { strip + CGFloat(rows) * row + below }

    /// iPhones without a home button. iOS draws the globe and the microphone
    /// under the keyboard itself, 75 pt high on every one of them.
    /// Large: Air, Plus, Max. On the others Apple's last row reaches 3 pt
    /// down into that area, where a keyboard like ours cannot draw; there the
    /// rows are 1.5 pt closer together instead, at the same total height.
    ///
    /// The strips are as high as Apple's, for when the keyboard opens straight
    /// away; see `afterSwitch` for the other case.
    static let large = KeyMetrics(strip: 46.5, row: 56, below: 1.5, side: 11 / 3, face: CGSize(width: 3, height: 6.5))
    static let regular = KeyMetrics(strip: 47, row: 52.5, below: -4, side: 11 / 3, face: CGSize(width: 3, height: 6))
    static let sideways = KeyMetrics(strip: 46, row: 40, below: -2, side: 11 / 3, face: CGSize(width: 3, height: 4))

    /// When the globe key switches to a keyboard like ours, iOS 27 puts 17 pt
    /// of its own above it, upright only. The strip is that much lower then,
    /// so that switching doesn't change the height (see ArrivalTracker).
    var afterSwitch: KeyMetrics {
        var m = self
        m.strip -= 17
        return m
    }

    /// iPads, and iPhones with a home button (where the globe is one of our keys).
    static func plain(row: CGFloat, side: CGFloat) -> KeyMetrics {
        KeyMetrics(strip: 44, row: row, below: 0, side: side, face: CGSize(width: 3, height: 5))
    }

    /// `screen`: the screen as it is turned now. `side`: for the plain sizes.
    static func current(style: LayoutStyle, screen: CGSize, isPhone: Bool, globe: Bool,
                        switchedTo: Bool = false, side: CGFloat = 0) -> KeyMetrics {
        let landscape = screen.width > screen.height
        switch style {
        case .pad:      return plain(row: landscape ? 86 : 66, side: side)
        case .padLarge: return plain(row: landscape ? 80 : 62, side: side)
        case .phone:
            guard isPhone, !globe else { return plain(row: 54, side: side) }
            if landscape { return sideways }
            let m = screen.width >= 410 ? large : regular
            return switchedTo ? m.afterSwitch : m
        }
    }
}
#endif
