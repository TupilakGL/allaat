#if canImport(UIKit)
import UIKit

/// The words in the clipboard history, in the app's language.
public struct ClipboardTexts: Sendable {
    var title, empty, needsFullAccess, denied, clear: String
    public init(title: String, empty: String, needsFullAccess: String, denied: String, clear: String) {
        self.title = title; self.empty = empty
        self.needsFullAccess = needsFullAccess; self.denied = denied; self.clear = clear
    }
}

/// The clipboard history, which slides in from the left beside the keys as
/// the number pad does from the right: the kept texts as cards. A tap types
/// one; its × removes it.
@MainActor
final class ClipboardView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onInsert: ((String) -> Void)?
    var onRemove: ((String) -> Void)?
    var onClear: (() -> Void)?
    var onClose: (() -> Void)?
    /// Haptic + click, supplied by the panel so settings apply here too.
    var onFeedback: (() -> Void)?

    private let texts: ClipboardTexts
    private let theme: KeyTheme
    private var items: [String] = []
    private let grid: UICollectionView
    private let bar = UIStackView()
    private let title = UILabel()
    private let message = UILabel()
    private let trash = UIButton(type: .system)
    private var disarmTimer: Timer?
    private static let gap: CGFloat = 6
    /// Erfalasorput: the bar lies on the flag's red half, so it is white.
    private var isFlag: Bool { theme == .erfalasorput }
    private var barTint: UIColor { isFlag ? .white : .label }

    init(texts: ClipboardTexts, theme: KeyTheme) {
        self.texts = texts
        self.theme = theme
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = Self.gap
        layout.minimumInteritemSpacing = Self.gap
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.register(Card.self, forCellWithReuseIdentifier: "c")
        grid.delaysContentTouches = false
        if #available(iOS 26.0, *) {               // no blurred edges (see EmojiView)
            grid.topEdgeEffect.isHidden = true
            grid.bottomEdgeEffect.isHidden = true
        }

        message.font = .systemFont(ofSize: 14)
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 0
        if isFlag {                                // readable across the flag's two colours
            message.textColor = .label
            message.backgroundColor = KeyboardColors.flagKey
            message.layer.cornerRadius = 10
            message.clipsToBounds = true
        }

        let close = UIButton(type: .system)
        close.setImage(Self.symbol("chevron.left", 17), for: .normal)
        close.tintColor = barTint
        close.addAction(UIAction { [weak self] _ in self?.onFeedback?(); self?.onClose?() }, for: .touchUpInside)

        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.6

        trash.setImage(Self.symbol("trash", 16), for: .normal)
        trash.accessibilityLabel = texts.clear
        trash.addAction(UIAction { [weak self] _ in self?.trashTapped() }, for: .touchUpInside)

        for v in [close, title, trash] { bar.addArrangedSubview(v) }
        for v in [grid, message, bar] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            grid.bottomAnchor.constraint(equalTo: bar.topAnchor),
            message.centerYAnchor.constraint(equalTo: grid.centerYAnchor),
            message.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            message.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            bar.heightAnchor.constraint(equalToConstant: 40),
            close.widthAnchor.constraint(equalToConstant: 44),
            trash.widthAnchor.constraint(equalToConstant: 44),
        ])
        disarm()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private static func symbol(_ name: String, _ size: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
    }

    /// `denied`: the user, or iOS, just refused to let Allaat read the text
    /// on the clipboard.
    func show(_ items: [String], fullAccess: Bool, denied: Bool) {
        self.items = items
        message.text = !fullAccess ? texts.needsFullAccess : denied ? texts.denied : texts.empty
        message.isHidden = !items.isEmpty
        trash.isEnabled = !items.isEmpty
        disarm()
        grid.reloadData()
    }

    // MARK: - clearing

    /// The first tap asks, in the bar; a second within three seconds erases.
    /// (A keyboard cannot show an alert.)
    private func trashTapped() {
        onFeedback?()
        if disarmTimer != nil { disarm(); onClear?(); return }
        title.text = texts.clear
        title.textColor = isFlag ? .white : .systemRed
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        trash.tintColor = title.textColor
        disarmTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.disarm() }
        }
    }

    private func disarm() {
        disarmTimer?.invalidate(); disarmTimer = nil
        title.text = texts.title
        title.textColor = isFlag ? .white : .secondaryLabel
        title.font = .systemFont(ofSize: 15)
        trash.tintColor = barTint
    }

    // MARK: - cards

    private var cardColor: UIColor {
        switch theme {
        case .glow: return KeyboardColors.glowKey
        case .classic: return KeyboardColors.classicKey
        case .erfalasorput: return KeyboardColors.flagKey
        case .iosGlass: return KeyboardColors.iosGlassKey
        case .ios: return KeyboardColors.iosKey
        default: return KeyboardColors.key
        }
    }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "c", for: ip) as! Card
        let text = items[ip.item]
        c.normalColor = cardColor
        if isFlag {
            c.contentView.layer.borderWidth = 1
            c.contentView.layer.borderColor = KeyboardColors.flagDarkRed.cgColor
        }
        // Only the start shows: laying out a very long text would be slow.
        c.label.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        c.onRemove = { [weak self] in self?.onFeedback?(); self?.onRemove?(text) }
        return c
    }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt ip: IndexPath) -> CGSize {
        CGSize(width: max(cv.bounds.width, 1), height: 50)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: false)
        onFeedback?()
        onInsert?(items[ip.item])
    }

    // A touch between the cards stops here: passed on to the panel, it would
    // press the nearest key.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}

    override func layoutSubviews() {
        let before = grid.bounds.width
        super.layoutSubviews()
        if grid.bounds.width != before { grid.collectionViewLayout.invalidateLayout() }
    }

    private final class Card: UICollectionViewCell {
        let label = UILabel()
        var onRemove: (() -> Void)?
        var normalColor: UIColor = .clear { didSet { contentView.backgroundColor = normalColor } }

        override init(frame: CGRect) {
            super.init(frame: frame)
            contentView.layer.cornerRadius = 10
            contentView.layer.cornerCurve = .continuous
            label.font = .systemFont(ofSize: 14)
            label.textColor = .label
            label.numberOfLines = 2
            let x = UIButton(type: .system)
            x.setImage(ClipboardView.symbol("xmark", 11), for: .normal)
            x.tintColor = .secondaryLabel
            x.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .touchUpInside)
            for v in [label, x] {
                v.translatesAutoresizingMaskIntoConstraints = false
                contentView.addSubview(v)
            }
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: x.leadingAnchor),
                label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                x.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                x.topAnchor.constraint(equalTo: contentView.topAnchor),
                x.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
                x.widthAnchor.constraint(equalToConstant: 34),
            ])
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var isHighlighted: Bool {
            didSet { contentView.backgroundColor = isHighlighted ? .systemGray3 : normalColor }
        }
    }
}
#endif
