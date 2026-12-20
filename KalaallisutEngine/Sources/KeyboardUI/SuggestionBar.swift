#if canImport(UIKit)
import UIKit
import KalaallisutEngine

/// The three-slot prediction strip above the keys.
///
/// Suggestions coming from the automaton rather than the corpus are marked,
/// because in a polysynthetic language those are ordinary — not a fallback the
/// user should be surprised by.
///
/// The three buttons are created once and only retitled. Rebuilding them —
/// and their constraints — on every keystroke was a measurable part of the
/// typing lag.
///
/// The strip draws only; `KeyboardPanel` handles its touches, as it does the
/// keys'. As plain buttons, taps in the gutters between slots hit nothing, and
/// a tap iOS cancelled for its own gestures (or one that drifted) never
/// fired — suggestions were "sometimes hard to click". Now any touch in the
/// strip picks the nearest visible slot, and a cancelled touch still counts.
public final class SuggestionBar: UIView {
    public var onPick: ((Suggestion) -> Void)?

    private let stack = UIStackView()
    private var buttons: [UIButton] = []
    private var current: [Suggestion] = []

    /// Gutter between slots: long Greenlandic words routinely fill a whole
    /// slot and need breathing room either side of the hairline.
    private static let gutter: CGFloat = 15

    public override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually     // hidden slots drop out cleanly
        stack.alignment = .fill
        stack.spacing = Self.gutter
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for i in 0..<3 {
            let b = UIButton(type: .system)
            b.titleLabel?.font = .systemFont(ofSize: 17, weight: i == 0 ? .semibold : .regular)
            b.titleLabel?.adjustsFontSizeToFitWidth = true
            b.titleLabel?.minimumScaleFactor = 0.5
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.clipsToBounds = false
            b.isHidden = true
            b.isUserInteractionEnabled = false
            if i > 0 { addHairline(to: b) }
            stack.addArrangedSubview(b)
            buttons.append(b)
        }
    }
    public required init?(coder: NSCoder) { fatalError("not used") }

    /// The visible slot nearest to `x` (in this view's coordinates), counting
    /// the gutters and margins, or nil when the strip is empty.
    public func slot(at x: CGFloat) -> Int? {
        var best: Int?, bestD = CGFloat.greatestFiniteMagnitude
        for (i, b) in buttons.enumerated() where !b.isHidden && i < current.count {
            let f = b.convert(b.bounds, to: self)
            let d = max(f.minX - x, 0, x - f.maxX)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// What the strip currently shows, left to right.
    public var shown: [Suggestion] { current }

    /// When the strip's content last changed (for the touch log: a word
    /// that moved just before a tap is a likely "miss").
    public private(set) var changedAt: CFTimeInterval = 0

    public func setHighlighted(_ i: Int, _ on: Bool) {
        guard i < buttons.count else { return }
        buttons[i].isHighlighted = on
    }

    /// A 1pt divider centred in the gutter to the button's left. It lives
    /// inside the button, so it hides and shows with its slot.
    private func addHairline(to b: UIButton) {
        let line = UIView()
        line.backgroundColor = .separator
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(line)
        NSLayoutConstraint.activate([
            line.widthAnchor.constraint(equalToConstant: 1),
            line.centerXAnchor.constraint(equalTo: b.leadingAnchor, constant: -Self.gutter / 2),
            line.topAnchor.constraint(equalTo: b.topAnchor, constant: 9),
            line.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -9),
        ])
    }

    private func pick(_ i: Int) {
        guard i < current.count else { return }
        onPick?(current[i])
    }

    public func show(_ suggestions: [Suggestion]) {
        let shown = Array(suggestions.prefix(3))
        // Whole suggestions, not just their words: the same word can mean
        // "complete the current word" or "replace the previous one".
        guard shown != current else { return }
        current = shown
        changedAt = CACurrentMediaTime()
        for (i, b) in buttons.enumerated() {
            guard i < shown.count else { b.isHidden = true; continue }
            let s = shown[i]
            if s.opensPasswords {
                // a key symbol and "Passwords", as the system keyboard shows it
                let t = NSMutableAttributedString()
                if let key = UIImage(systemName: "key.fill") {
                    t.append(NSAttributedString(attachment: NSTextAttachment(
                        image: key.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal))))
                    t.append(NSAttributedString(string: " "))
                }
                t.append(NSAttributedString(string: s.word, attributes: [
                    .font: UIFont.systemFont(ofSize: 17), .foregroundColor: UIColor.secondaryLabel]))
                b.setAttributedTitle(t, for: .normal)
                b.isHidden = false
                continue
            }
            b.setAttributedTitle(nil, for: .normal)
            b.setTitle(s.word, for: .normal)
            b.setTitleColor(s.fromMorphology ? .secondaryLabel : .label, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: s.isEmoji ? 24 : 17,
                                             weight: i == 0 && !s.isEmoji ? .semibold : .regular)
            b.isHidden = false
        }
    }
}
#endif
