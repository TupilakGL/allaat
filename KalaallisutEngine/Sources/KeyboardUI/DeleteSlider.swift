#if canImport(UIKit)
import UIKit

/// The slider the delete key's row turns into while delete is held: the key,
/// now blue, slides along a ruler with a long mark for every word. It only
/// draws; the finger is still the delete key's, and the panel follows it.
@MainActor
final class DeleteSlider: UIView {
    private let track = UIView()
    private let trail = UIView()
    private let knob = UIView()
    private let icon = UIImageView()
    private var marks: [(view: UIView, x: CGFloat)] = []
    private let markColor = UIColor.secondaryLabel.withAlphaComponent(0.45)
    private let trailMarkColor: UIColor
    /// How the key faces sit in the key grid.
    private static let inset = CGSize(width: 3, height: 5)

    init(theme: KeyTheme) {
        let color: UIColor, trackColor: UIColor, trailColor: UIColor
        switch theme {
        case .erfalasorput:
            (color, trackColor, trailColor) = (KeyboardColors.flagDarkRed, KeyboardColors.flagKey, KeyboardColors.flagPressedKey)
        case .classic:
            (color, trackColor, trailColor) = (KeyboardColors.classicBlue, KeyboardColors.classicTrack, KeyboardColors.classicTrail)
        default:
            (color, trackColor, trailColor) = (.systemBlue, .systemGray4, .systemBlue.withAlphaComponent(0.3))
        }
        trailMarkColor = color.withAlphaComponent(0.7)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        let r: CGFloat = 8.5
        track.backgroundColor = trackColor
        track.layer.cornerRadius = r
        track.layer.cornerCurve = .continuous
        track.clipsToBounds = true
        addSubview(track)
        trail.backgroundColor = trailColor
        track.addSubview(trail)
        knob.backgroundColor = color
        knob.layer.cornerRadius = r
        knob.layer.cornerCurve = .continuous
        knob.layer.shadowColor = UIColor.black.cgColor
        knob.layer.shadowOpacity = 0.25
        knob.layer.shadowRadius = 3
        knob.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(knob)
        icon.image = UIImage(systemName: "delete.left",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular))
        icon.tintColor = .white
        icon.contentMode = .center
        knob.addSubview(icon)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Draws the ruler. `key`: the delete key's frame in this view, where the
    /// knob starts; `step`: the way from word to word; `sentences`: the words
    /// (counted from the end) that leave whole sentences, marked longest.
    func prepare(key: CGRect, step: CGFloat, words: Int, sentences: Set<Int>) {
        track.frame = bounds.insetBy(dx: Self.inset.width, dy: Self.inset.height)
        knob.bounds = CGRect(origin: .zero, size: key.insetBy(dx: Self.inset.width, dy: Self.inset.height).size)
        icon.frame = knob.bounds
        marks.forEach { $0.view.removeFromSuperview() }
        marks = []
        let parts = step >= 40 ? 4 : step >= 24 ? 2 : 1
        for i in 0...(words * parts) {
            let x = key.midX - CGFloat(i) * step / CGFloat(parts) - track.frame.minX
            guard x > 6 else { break }
            let whole = i % parts == 0
            let h: CGFloat = !whole ? 8 : sentences.contains(i / parts) ? 26 : 16
            let v = UIView(frame: CGRect(x: x - (whole ? 1 : 0.5), y: track.bounds.midY - h / 2,
                                         width: whole ? 2 : 1, height: h))
            v.layer.cornerRadius = whole ? 1 : 0.5
            track.addSubview(v)
            marks.append((v, x))
        }
        moveKnob(to: key.midX)
    }

    /// Puts the knob's centre at `x` (in this view), within the track.
    func moveKnob(to x: CGFloat) {
        let half = knob.bounds.width / 2
        let c = min(max(x, track.frame.minX + half), track.frame.maxX - half)
        knob.center = CGPoint(x: c, y: track.frame.midY)
        let t = c - track.frame.minX
        trail.frame = CGRect(x: t, y: 0, width: max(track.bounds.width - t, 0), height: track.bounds.height)
        for m in marks { m.view.backgroundColor = m.x > t ? trailMarkColor : markColor }
    }
}
#endif
