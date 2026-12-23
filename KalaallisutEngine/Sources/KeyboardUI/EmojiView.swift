#if canImport(UIKit)
import UIKit

/// The emoji panel, shown in place of the keys: as a page (a tap on the
/// emoji key) or as a drawer for one pick (a hold).
///
/// A third-party keyboard cannot open the system emoji keyboard — there is no
/// API for it — so, like other keyboards, this one carries its own: a
/// horizontally scrolling grid in system order, a tab bar to jump between
/// categories, a Recents tab, and skin tones on long press. Emoji come from
/// Unicode's emoji-test.txt (see EmojiData.swift and tools/emoji/gen_emoji.py).
@MainActor
final class EmojiView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onInsert: ((String) -> Void)?
    var onBackspace: (() -> Void)?
    var onLetters: (() -> Void)?
    /// Haptic + click, supplied by the panel so settings apply here too.
    var onFeedback: (() -> Void)?
    /// Event kinds for the app's touch check (never which emoji).
    var onLog: ((String) -> Void)?

    private static let recentsKey = "kukkuniiaat.recentEmoji"
    private static let tonesKey = "kukkuniiaat.emojiTones"
    private static let recentsMax = 32
    private static let rows = 5

    /// Emoji per tab; tab 0 is Recents (possibly empty, then hidden).
    private var sections: [[String]] = []
    private let symbols = ["clock"] + EmojiData.tabs.map(\.symbol)
    private let categories: [[String]] = EmojiData.tabs.map { $0.emoji.split(separator: " ").map(String.init) }

    /// Base emoji -> its five skin-tone variants; and any variant -> its base.
    private static let toneTable: (variants: [String: [String]], base: [String: String]) = {
        var v: [String: [String]] = [:], b: [String: String] = [:]
        for line in EmojiData.tones.split(separator: "\n") {
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count == 6 else { continue }
            v[parts[0]] = Array(parts[1...])
            for p in parts { b[p] = parts[0] }
        }
        return (v, b)
    }()
    /// The tone last picked for each base emoji; the grid shows it, as the
    /// system keyboard does.
    private var chosenTones: [String: String] =
        UserDefaults.standard.dictionary(forKey: tonesKey) as? [String: String] ?? [:]

    private var tonePopup: UIView?
    private var toneCells: [UILabel] = []
    private var toneChoices: [String] = []
    private var toneSelected: Int?

    private let grid: UICollectionView
    private let tabBar = UIStackView()
    /// "ABC" on the page; an arrow down on the drawer, which returns to
    /// whichever keys were there.
    private let abc = UIButton(type: .system)
    var isDrawer = false { didSet { if isDrawer != oldValue { updateFirstButton() } } }
    private func updateFirstButton() {
        abc.setTitle(isDrawer ? nil : "ABC", for: .normal)
        abc.setImage(isDrawer ? UIImage(systemName: "chevron.down",
                                        withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)) : nil,
                     for: .normal)
    }
    private var tabButtons: [UIButton] = []
    private var backspaceTimer: Timer?

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.dataSource = self
        grid.delegate = self
        grid.register(Cell.self, forCellWithReuseIdentifier: "e")
        grid.delaysContentTouches = false          // taps register immediately
        grid.translatesAutoresizingMaskIntoConstraints = false
        // iOS 26 blurs content at a scroll view's edges; here that showed as
        // a smeared band along the top of the grid, under the suggestion strip.
        if #available(iOS 26.0, *) {
            grid.topEdgeEffect.isHidden = true
            grid.bottomEdgeEffect.isHidden = true
            grid.leftEdgeEffect.isHidden = true
            grid.rightEdgeEffect.isHidden = true
        }
        addSubview(grid)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        hold.minimumPressDuration = 0.35
        grid.addGestureRecognizer(hold)

        tabBar.axis = .horizontal
        tabBar.distribution = .fillEqually
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabBar)

        updateFirstButton()
        abc.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        abc.tintColor = .label
        abc.addAction(UIAction { [weak self] _ in self?.onFeedback?(); self?.onLetters?() }, for: .touchUpInside)
        tabBar.addArrangedSubview(abc)

        for (i, name) in symbols.enumerated() {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: name,
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)),
                       for: .normal)
            b.tintColor = .secondaryLabel
            b.addAction(UIAction { [weak self] _ in self?.jump(to: i) }, for: .touchUpInside)
            tabBar.addArrangedSubview(b)
            tabButtons.append(b)
        }

        let del = UIButton(type: .system)
        del.setImage(UIImage(systemName: "delete.left",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)),
                     for: .normal)
        del.tintColor = .label
        // Hold to repeat, as on the letter keys.
        del.addAction(UIAction { [weak self] _ in self?.backspaceDown() }, for: .touchDown)
        for e in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] {
            del.addAction(UIAction { [weak self] _ in self?.backspaceUp() }, for: e)
        }
        tabBar.addArrangedSubview(del)

        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            grid.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            tabBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            tabBar.heightAnchor.constraint(equalToConstant: 40),
        ])
        reload()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - data

    private static var recents: [String] {
        get { UserDefaults.standard.stringArray(forKey: recentsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: recentsKey) }
    }

    /// Re-reads Recents. Called each time the panel is shown, not on every
    /// tap: the grid must not reshuffle under the finger.
    func reload() {
        sections = [Self.recents] + categories
        tabButtons[0].isHidden = sections[0].isEmpty
        grid.reloadData()
        grid.layoutIfNeeded()
        jump(to: sections[0].isEmpty ? 1 : 0, feedback: false)
    }

    private func jump(to tab: Int, feedback: Bool = true) {
        guard tab < sections.count, !sections[tab].isEmpty else { return }
        if feedback { onFeedback?() }
        grid.scrollToItem(at: IndexPath(item: 0, section: tab), at: .left, animated: false)
        highlight(tab)
    }

    private func highlight(_ tab: Int) {
        for (i, b) in tabButtons.enumerated() { b.tintColor = i == tab ? .label : .secondaryLabel }
    }

    // MARK: - backspace

    private func backspaceDown() {
        onFeedback?()
        onBackspace?()
        backspaceTimer?.invalidate()
        backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onBackspace?() }
                }
            }
        }
    }
    private func backspaceUp() { backspaceTimer?.invalidate(); backspaceTimer = nil }

    // MARK: - grid

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { sections[s].count }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "e", for: ip) as! Cell
        c.label.text = display(ip)
        c.label.font = .systemFont(ofSize: floor(cellSide * 0.78))
        return c
    }

    private var cellSide: CGFloat { max(floor(grid.bounds.height / CGFloat(Self.rows)), 24) }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt ip: IndexPath) -> CGSize {
        CGSize(width: cellSide + 4, height: cellSide)
    }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout,
                        insetForSectionAt s: Int) -> UIEdgeInsets {
        sections[s].isEmpty ? .zero : UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 12)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: false)
        onFeedback?()
        insert(display(ip))
    }

    /// What a grid slot shows: Recents as stored, otherwise the base emoji in
    /// the tone last picked for it.
    private func display(_ ip: IndexPath) -> String {
        let e = sections[ip.section][ip.item]
        return ip.section == 0 ? e : (chosenTones[e] ?? e)
    }

    private func insert(_ e: String) {
        onInsert?(e)
        var r = Self.recents.filter { $0 != e }
        r.insert(e, at: 0)
        Self.recents = Array(r.prefix(Self.recentsMax))
    }

    // Touches between the emoji end here: under the drawer the keys are still
    // in place, and would type.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}

    // MARK: - skin tones

    /// Hold and slide to a tone, then lift: that tone is typed. Hold and lift
    /// without sliding: the row stays open to tap a tone — lifting used to
    /// type the default at once, so the tones only flashed and seemed not to
    /// appear. A tap elsewhere closes it.
    private var toneStart: Int?
    private var toneMoved = false
    private var toneOrigin: CGPoint = .zero
    private var toneSticky = false
    private var toneDismiss: UIControl?

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            guard let ip = grid.indexPathForItem(at: g.location(in: grid)),
                  let cell = grid.cellForItem(at: ip) else { onLog?("emoji hold → not on an emoji"); return }
            let shown = display(ip)
            let base = Self.toneTable.base[shown] ?? shown
            guard let variants = Self.toneTable.variants[base] else { onLog?("emoji hold → this emoji has no skin tones"); return }
            onLog?("emoji hold → tone row shown")
            showTones(base: base, variants: variants, current: shown,
                      over: cell.convert(cell.bounds, to: self))
            toneStart = toneSelected
            toneMoved = false
            toneOrigin = p
        case .changed:
            // Follow the finger only once it really slides: at the screen's
            // edge the row is shifted, so the finger's resting spot is over a
            // different tone and a still hold would otherwise "pick" it.
            if !toneMoved, hypot(p.x - toneOrigin.x, p.y - toneOrigin.y) > 10 { toneMoved = true }
            if toneMoved { trackTones(at: p) }
        case .ended:
            guard tonePopup != nil else { return }
            if !toneMoved, hypot(p.x - toneOrigin.x, p.y - toneOrigin.y) > 10 { toneMoved = true }
            if toneMoved {
                trackTones(at: p)
                if let i = toneSelected { pickTone(i) } else { hideTones() }
            } else {
                openTonesForTapping()
            }
        default:
            if !toneSticky { hideTones() }
        }
    }

    private func pickTone(_ i: Int) {
        guard i < toneChoices.count else { return hideTones() }
        let pick = toneChoices[i], base = toneChoices[0]
        if pick == base { chosenTones[base] = nil } else { chosenTones[base] = pick }
        UserDefaults.standard.set(chosenTones, forKey: Self.tonesKey)
        onFeedback?()
        insert(pick)
        hideTones()
        grid.reloadData()
    }

    /// The row stays up; tap a tone to type it, or anywhere else to close.
    private func openTonesForTapping() {
        guard let popup = tonePopup else { return }
        toneSticky = true
        let shield = UIControl(frame: bounds)
        shield.backgroundColor = .clear
        shield.addAction(UIAction { [weak self] _ in self?.hideTones() }, for: .touchDown)
        insertSubview(shield, belowSubview: popup)
        toneDismiss = shield
        popup.isUserInteractionEnabled = true
        popup.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapTone(_:))))
    }

    @objc private func tapTone(_ g: UITapGestureRecognizer) {
        guard let popup = tonePopup, !toneCells.isEmpty else { return }
        onLog?("  tone tapped")
        let q = g.location(in: popup)
        let side = toneCells[0].bounds.width
        pickTone(min(max(Int((q.x - 4) / side), 0), toneCells.count - 1))
    }

    /// The row can rise above this view's top (over the suggestion strip);
    /// touches there must still reach it.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if let p = tonePopup, p.isUserInteractionEnabled, p.frame.contains(point) { return true }
        return super.point(inside: point, with: event)
    }

    /// Default yellow plus five tones in a row above the pressed emoji, the
    /// current one highlighted.
    private func showTones(base: String, variants: [String], current: String, over cell: CGRect) {
        hideTones()
        toneChoices = [base] + variants
        let side = max(cell.height, 36), h = side + 8
        let w = side * CGFloat(toneChoices.count) + 8
        let x = min(max(cell.midX - w / 2, 2), bounds.width - w - 2)
        let popup: UIView, content: UIView
        if #available(iOS 26.0, *) {
            let v = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            v.cornerConfiguration = .corners(radius: .fixed(14))
            popup = v; content = v.contentView
        } else {
            let v = UIView()
            v.backgroundColor = KeyboardColors.popup
            v.layer.cornerRadius = 12
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.3
            v.layer.shadowRadius = 4
            v.layer.shadowOffset = CGSize(width: 0, height: 2)
            popup = v; content = v
        }
        popup.isUserInteractionEnabled = false
        // Above the emoji; for the top row it rises over the suggestion strip.
        popup.frame = CGRect(x: x, y: cell.minY - h - 2, width: w, height: h)
        toneCells = toneChoices.enumerated().map { i, s in
            let l = UILabel(frame: CGRect(x: 4 + CGFloat(i) * side, y: 4, width: side, height: side))
            l.text = s
            l.font = .systemFont(ofSize: floor(side * 0.72))
            l.textAlignment = .center
            l.layer.cornerRadius = 8
            l.layer.cornerCurve = .continuous
            l.clipsToBounds = true
            content.addSubview(l)
            return l
        }
        addSubview(popup)
        tonePopup = popup
        selectTone(toneChoices.firstIndex(of: current) ?? 0)
        onFeedback?()
    }

    /// Follow the finger along the row; far from it, nothing is selected and
    /// letting go cancels.
    private func trackTones(at p: CGPoint) {
        guard let popup = tonePopup, !toneCells.isEmpty else { return }
        let q = convert(p, to: popup)
        var i: Int? = nil
        if q.y > -60, q.y < popup.bounds.maxY + 80 {
            let side = toneCells[0].bounds.width
            i = min(max(Int((q.x - 4) / side), 0), toneCells.count - 1)
        }
        if i != toneSelected { selectTone(i) }
    }

    private func selectTone(_ i: Int?) {
        toneSelected = i
        for (j, l) in toneCells.enumerated() {
            l.backgroundColor = j == i ? .systemBlue.withAlphaComponent(0.35) : .clear
        }
    }

    private func hideTones() {
        tonePopup?.removeFromSuperview()
        tonePopup = nil
        toneDismiss?.removeFromSuperview()
        toneDismiss = nil
        toneSticky = false
        toneStart = nil
        toneCells = []
        toneChoices = []
        toneSelected = nil
    }

    func scrollViewWillBeginDragging(_ sv: UIScrollView) {
        if tonePopup != nil { onLog?("  tone row closed by a scroll") }
        hideTones()
    }

    func scrollViewDidScroll(_ sv: UIScrollView) {
        let p = CGPoint(x: sv.contentOffset.x + 4, y: grid.bounds.midY)
        if let ip = grid.indexPathForItem(at: p) { highlight(ip.section) }
    }

    override func layoutSubviews() {
        let before = grid.bounds.height
        super.layoutSubviews()
        if grid.bounds.height != before { grid.collectionViewLayout.invalidateLayout() }
    }

    private final class Cell: UICollectionViewCell {
        let label = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            label.textAlignment = .center
            // Wide emoji (🫡, 🧑‍🤝‍🧑) shrink to their cell instead of being cut off.
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
            label.frame = contentView.bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(label)
            contentView.layer.cornerRadius = 8
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var isHighlighted: Bool {
            didSet { contentView.backgroundColor = isHighlighted ? .systemGray4 : .clear }
        }
    }
}
#endif
