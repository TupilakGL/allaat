#if canImport(UIKit)
import UIKit

/// Shown by the extension instead of `KeyboardPanel` until the one-time
/// purchase is recorded.
///
/// Keyboard extensions cannot open URLs or call into `UIApplication` — that
/// API is withheld from this extension point regardless of Full Access — so
/// there is no "open the app" button that actually does anything. This view
/// can only explain that plainly and leave the mandatory next-keyboard key
/// live, so the user is never stuck unable to switch away.
public final class LockedKeyboardView: UIView {
    public var onNextKeyboard: (() -> Void)?

    /// `message` is passed in by the extension in the app's language (AppText).
    public init(showsNextKeyboardKey: Bool = true,
                message: String = "Open the Allaat app to unlock the keyboard — a one-time purchase, no subscription.") {
        super.init(frame: .zero)
        backgroundColor = KeyboardColors.background

        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit

        let title = UILabel()
        title.text = "Allaat"
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textAlignment = .center

        let body = UILabel()
        body.text = message
        body.font = .systemFont(ofSize: 15)
        body.textColor = .secondaryLabel
        body.textAlignment = .center
        body.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, title, body])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let globe = UIButton(type: .system)
        globe.setImage(UIImage(systemName: "globe"), for: .normal)
        globe.tintColor = .label
        globe.addAction(UIAction { [weak self] _ in self?.onNextKeyboard?() }, for: .touchUpInside)
        globe.translatesAutoresizingMaskIntoConstraints = false
        globe.isHidden = !showsNextKeyboardKey
        addSubview(globe)

        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -14),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),

            globe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            globe.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            globe.widthAnchor.constraint(equalToConstant: 44),
            globe.heightAnchor.constraint(equalToConstant: 44),
        ])
    }
    public required init?(coder: NSCoder) { fatalError("not used") }
}
#endif
