#if canImport(UIKit)
import UIKit

/// The touchpad that slides down over the keys when the space bar is held.
///
/// It only draws, apart from the arrow that closes it: the finger that held
/// the space bar goes on moving the cursor, and that touch belongs to the
/// panel, so the panel handles the later strokes too.
@MainActor
final class TouchpadView: UIView {
    var onClose: (() -> Void)?

    /// Slides inside this view, which clips it: it comes out from under the
    /// suggestion strip.
    private let sheet = UIView()
    private let pad = UIView()
    private let hint = UIImageView()
    private let dot = UIView()
    private let close = UIButton(type: .system)
    private static let barHeight: CGFloat = 40

    init(theme: KeyTheme) {
        super.init(frame: .zero)
        clipsToBounds = true
        addSubview(sheet)

        switch theme {
        case .ios:           pad.backgroundColor = KeyboardColors.iosKey
        case .iosGlass:      pad.backgroundColor = KeyboardColors.iosGlassKey
        case .classic:       pad.backgroundColor = KeyboardColors.classicKey
        case .glow:          pad.backgroundColor = KeyboardColors.glowKey
        case .erfalasorput:  pad.backgroundColor = KeyboardColors.flagKey
        default:             pad.backgroundColor = KeyboardColors.key
        }
        pad.layer.cornerRadius = 14
        pad.layer.cornerCurve = .continuous
        pad.clipsToBounds = true
        if theme == .erfalasorput {
            pad.layer.borderWidth = 1
            pad.layer.borderColor = KeyboardColors.flagDarkRed.cgColor
        }
        sheet.addSubview(pad)

        hint.image = UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .light))
        hint.tintColor = .tertiaryLabel
        hint.contentMode = .center
        pad.addSubview(hint)

        dot.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.3)
        dot.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        dot.layer.cornerRadius = 22
        dot.alpha = 0
        pad.addSubview(dot)

        close.setImage(UIImage(systemName: "chevron.up",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)),
                       for: .normal)
        close.tintColor = theme == .erfalasorput ? .white : .label
        close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        sheet.addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Everything but the arrow falls through to the panel.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === close ? v : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sheet.bounds = bounds
        sheet.center = CGPoint(x: bounds.midX, y: bounds.midY)
        let b = Self.barHeight
        pad.frame = CGRect(x: 6, y: 6, width: max(bounds.width - 12, 0), height: max(bounds.height - b - 8, 0))
        hint.frame = pad.bounds
        close.frame = CGRect(x: 0, y: bounds.height - b - 2, width: bounds.width, height: b)
    }

    /// Up under the suggestion strip, or down over the keys.
    func place(down: Bool) {
        sheet.transform = down ? .identity : CGAffineTransform(translationX: 0, y: -bounds.height)
    }

    /// Shows where the finger is (a point in this view); nil when it lifts.
    func showFinger(at p: CGPoint?) {
        if let p { dot.center = convert(p, to: pad) }
        let on: CGFloat = p == nil ? 0 : 1
        guard dot.alpha != on else { return }
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.dot.alpha = on
            self.hint.alpha = 1 - on
        }
    }
}
#endif
