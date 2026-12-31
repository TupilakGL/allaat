#if canImport(UIKit)
import UIKit
import KalaallisutEngine

/// The keyboard itself: suggestion strip plus keys.
///
/// Holds all the behaviour, so the extension and the in-app preview are the
/// same code and cannot drift apart.
@MainActor
public final class KeyboardPanel: UIView {
    private let predictor: Predictor?
    private weak var target: TextTarget?

    private let suggestionBar = SuggestionBar()
    private let rowsStack = UIStackView()
    private var plane: KeyPlane = .letters
    private var isShifted = true          // start a sentence capitalised
    private var capsLock = false
    /// Shift pressed by the user, not set by auto-capitals: only then do the
    /// large iPad layout's number-row keys type the character above ("!"),
    /// so "1" at the start of a sentence stays "1".
    private var shiftByUser = false
    /// When shift was last tapped, and when a key (or a word picked, pasted or
    /// swiped) last changed the text: see `followText`.
    private var shiftTapped: CFTimeInterval = 0
    private var lastEdit: CFTimeInterval = 0
    private var shiftTimer: Timer?
    private var backspaceTimer: Timer?

    /// Reused for every key press: allocating a fresh glass view per
    /// keystroke was one of the main sources of typing lag.
    private var previewBubble: UIView?
    private let previewLabel = UILabel()

    /// The host text as of the last refresh. Reading `contextBefore` is a
    /// cross-process call into the host app, so it is read once per event and
    /// everything is derived from that one string; and when the host's
    /// `textDidChange` reports text we already handled, the refresh is skipped.
    private var lastContext: String?

    /// Haptic tap on key press. Set by the extension from the shared
    /// KeyboardSettings; the in-app preview leaves it on.
    public var hapticsEnabled = true

    /// On-device personal learning (see PersonalLexicon). The extension sets
    /// both; nil or disabled means nothing is learned and nothing learned is
    /// used. The preview leaves it nil.
    public var lexicon: PersonalLexicon?
    public var learningEnabled = true { didSet { lastContext = nil } }
    private var activeLexicon: PersonalLexicon? { learningEnabled ? lexicon : nil }
    // The view-bound generator (iOS 17.5+) worked in the app's preview but
    // produced nothing in the extension, whose view lives in a scene hosted by
    // another app. The classic generator is not tied to a scene.
    private lazy var haptics = UIImpactFeedbackGenerator(style: .light)

    private var shiftAppliesToKeys: Bool { plane == .letters && (isShifted || capsLock) }

    /// iPhones without a home button get a system-drawn globe/dictation bar
    /// under third-party keyboards, and iOS says so through the view
    /// controller's `needsInputModeSwitchKey`. When it is false a second
    /// globe of our own is just a duplicate, so the key is left out and the
    /// space bar takes its width.
    private let showsNextKeyboardKey: Bool

    /// How the keys look (the app's Theme).
    public let theme: KeyTheme
    /// Whether keys (and the long-press popups) use Liquid Glass.
    public var usesGlass: Bool {
        if #available(iOS 26.0, *) { return theme == .glass }
        return false
    }

    public init(predictor: Predictor?, target: TextTarget, showsNextKeyboardKey: Bool = true,
                theme: KeyTheme = .glass) {
        self.predictor = predictor
        self.target = target
        self.showsNextKeyboardKey = showsNextKeyboardKey
        self.theme = theme
        super.init(frame: .zero)
        // Opaque in both modes, except a short fade at the very top. A clear
        // background let iOS's own live Liquid Glass material behind the
        // keyboard show through, and rendering that on every keystroke was
        // what still made glass keys feel late. The fade lets the frame iOS
        // draws above the keyboard (glass, tinted by what is behind it — a
        // chat wallpaper, say) run into the keyboard instead of ending in a
        // hard line; the keys themselves stay on solid ground.
        backgroundColor = .clear
        // Glow is a dark keyboard in light mode too, like a backlit one.
        if theme == .glow { overrideUserInterfaceStyle = .dark }
        // The flag is white and red in either mode; dark text on its white
        // half (the suggestion strip).
        if theme == .erfalasorput { overrideUserInterfaceStyle = .light }
        // iOS 27 Glass leaves the background clear, so the
        // system's live glass (tinted by what is behind) shows through, as on
        // Apple's keyboard — at the render cost measured above.
        if theme == .erfalasorput {
            let flag = FlagBackground()
            flag.isUserInteractionEnabled = false
            flag.frame = bounds
            flag.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(flag)
        } else if theme != .iosGlass {
            let bg: FadedBackground
            switch theme {
            case .glow:    bg = FadedBackground(color: KeyboardColors.glowBackground)
            case .ios:     bg = FadedBackground(color: KeyboardColors.iosBackground)
            case .classic: bg = FadedBackground(color: KeyboardColors.classicTop, bottom: KeyboardColors.classicBottom)
            default:       bg = FadedBackground(color: KeyboardColors.background)
            }
            bg.isUserInteractionEnabled = false
            bg.frame = bounds
            bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(bg)
        }
        build()
        // In the extension iOS has not handed over the field's text yet;
        // `updateSuggestions` sees to shift when it does.
        let ctx = target.contextBefore
        isShifted = Self.shouldCapitalise(after: ctx)
        rebuildKeys()
        suggest(for: ctx)
        // Docking, undocking or floating the iPad keyboard changes its width
        // class: switch between the iPad and iPhone arrangements.
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitUserInterfaceIdiom.self]) {
            (self: KeyboardPanel, _: UITraitCollection) in
            if Self.style(for: self.traitCollection) != self.style { self.rebuildKeys() }
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - layout

    /// The arrangement the keys are in now.
    public private(set) var style: LayoutStyle = .phone

    /// The iPad arrangement on a full-width iPad keyboard — the large one,
    /// with its number row, on the 12.9" / 13" iPads (1024 pt or more on the
    /// short side), as the system keyboard does; the iPhone one everywhere
    /// else, including the iPad's small floating keyboard.
    public static func style(for traits: UITraitCollection) -> LayoutStyle {
        guard traits.userInterfaceIdiom == .pad && traits.horizontalSizeClass == .regular else { return .phone }
        let s = UIScreen.main.bounds.size
        return min(s.width, s.height) >= 1000 ? .padLarge : .pad
    }

    /// The keyboard's height: the suggestion strip plus four key rows (five
    /// with the number row), as tall as the system keyboard (see KeyMetrics).
    /// `globe`: whether iOS asks for a globe key. `room`: see there.
    public static func preferredHeight(for traits: UITraitCollection, screen: CGSize, globe: Bool,
                                       numberRow: Bool = false, room: RoomAbove = .none) -> CGFloat {
        let style = style(for: traits)
        let m = KeyMetrics.current(style: style, screen: screen,
                                   isPhone: traits.userInterfaceIdiom == .phone, globe: globe,
                                   room: room)
        // An iPhone with a home button, sideways: little room, so the number
        // row adds less than a whole row.
        if style == .phone, globe, numberRow, screen.width > screen.height { return m.height(rows: 4) + 40 }
        return m.height(rows: numberRow || style == .padLarge ? 5 : 4)   // the large iPad has digits already
    }

    /// Room iOS has put above the keyboard: the suggestion strip is lower then.
    public var room = RoomAbove.none { didSet { if room != oldValue { updateMetrics() } } }

    /// The sizes the keys are laid out in now.
    private var metrics = KeyMetrics.plain(row: 54, side: 0)
    private var stripHeight: NSLayoutConstraint!, rowsBelow: NSLayoutConstraint!
    private var rowsLeading: NSLayoutConstraint!, rowsTrailing: NSLayoutConstraint!

    private func updateMetrics() {
        // Which way it is turned comes from our own width: while turning, the
        // screen may still answer with its old bounds, and nothing lays the
        // keys out again afterwards.
        let screen = UIScreen.main.bounds.size
        let short = min(screen.width, screen.height), long = max(screen.width, screen.height)
        let turned = bounds.width > short + 1
        let m = KeyMetrics.current(style: Self.style(for: traitCollection),
                                   screen: turned ? CGSize(width: long, height: short) : CGSize(width: short, height: long),
                                   isPhone: traitCollection.userInterfaceIdiom == .phone,
                                   globe: showsNextKeyboardKey, room: room,
                                   side: insetsKeys ? 3 : 0)
        guard m != metrics else { return }
        metrics = m
        stripHeight.constant = m.strip
        rowsBelow.constant = -m.below
        rowsLeading.constant = m.side
        rowsTrailing.constant = -m.side
        allKeyButtons.forEach { $0.faceInset = m.face }
    }

    /// The themes whose keys stay a little further from the edges, as the
    /// system keyboard's do.
    private var insetsKeys: Bool {
        [.ios, .iosGlass, .glow, .erfalasorput, .classic].contains(theme)
    }

    private func build() {
        suggestionBar.onPick = { [weak self] s in self?.accept(s) }
        suggestionBar.isUserInteractionEnabled = false   // the panel handles its touches too
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(suggestionBar)

        rowsStack.axis = .vertical
        rowsStack.distribution = .fillEqually
        rowsStack.isUserInteractionEnabled = false   // touches fall through to the panel
        isMultipleTouchEnabled = true                 // fast typists overlap key presses
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        // Glow: the light under the keys, between the background and them.
        if theme == .glow {
            backlightView.isUserInteractionEnabled = false
            backlightView.frame = bounds
            backlightView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(backlightView)
        }
        // Keys draw a static glass face (see KeyButton): live glass on every
        // key, even grouped in one UIGlassContainerEffect, delayed each
        // frame by one refresh.
        addSubview(rowsStack)

        stripHeight = suggestionBar.heightAnchor.constraint(equalToConstant: metrics.strip)
        rowsLeading = rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor)
        rowsTrailing = rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor)
        rowsBelow = rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        NSLayoutConstraint.activate([
            suggestionBar.topAnchor.constraint(equalTo: topAnchor),
            suggestionBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            suggestionBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            stripHeight,
            rowsStack.topAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            rowsLeading, rowsTrailing, rowsBelow,
        ])
        updateMetrics()
    }

    private var emojiView: EmojiView?

    /// Glow theme: holds the coloured lights under pressed keys.
    private let backlightView = UIView()

    /// Switches on a light under a pressed key (Glow theme): a soft patch of
    /// colour a little larger than the key, blurred by a shadow with a set
    /// path (no offscreen pass). The keys are opaque, so it shows only in
    /// the gaps and along the neighbours' edges. The key fades it out.
    func backlight(around rect: CGRect, color: UIColor) -> CALayer {
        let l = CALayer()
        l.frame = rect.insetBy(dx: -4, dy: -4)
        l.cornerRadius = 12
        l.backgroundColor = color.withAlphaComponent(0.7).cgColor
        l.shadowColor = color.cgColor
        l.shadowOpacity = 1
        l.shadowRadius = 18
        l.shadowOffset = .zero
        l.shadowPath = UIBezierPath(roundedRect: l.bounds.insetBy(dx: -8, dy: -8), cornerRadius: 18).cgPath
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backlightView.layer.addSublayer(l)
        CATransaction.commit()
        return l
    }

    private func rebuildKeys() {
        endDeleteSlide()
        for h in held { h.key.longPress?.invalidate() }
        held.removeAll()
        hideAlternates()
        hideNumpad(animated: false)
        hideClipboard(animated: false)
        hideEmojiDrawer(animated: false)
        hideTouchpad(animated: false)
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if plane == .emoji { return showEmoji() }
        rowsStack.isHidden = false
        emojiView?.isHidden = true
        style = Self.style(for: traitCollection)
        var rows = Layout.rows(for: plane, style: style, globe: showsNextKeyboardKey,
                               decimal: numberPadDecimal, calculatorOrder: calculatorOrder,
                               numberRow: numberRow)
        if clipboard != nil { rows = Layout.addingClipboard(to: rows, style: style) }
        if style == .phone, !showsNextKeyboardKey { rows = Layout.withSystemBottomRow(rows) }
        for fullRow in rows {
            let row = fullRow.filter { showsNextKeyboardKey || $0.action != .nextKeyboard }
            let h = UIStackView()
            h.axis = .horizontal
            h.distribution = .fill
            // Widths are expressed relative to the row's first real key, so
            // rows stay aligned at any device width.
            let refKey = row.first { $0.action != .gap } ?? row[0]
            var reference: UIView?
            var pending: [(UIView, CGFloat)] = []      // gaps seen before the reference
            for key in row {
                let v: UIView
                if key.action == .gap {
                    // Blank indent. Not a KeyButton, so touches on it go to
                    // the nearest real key (a / l), as on the system keyboard.
                    v = UIView()
                    v.isUserInteractionEnabled = false
                } else {
                    let b = KeyButton(key: key, theme: theme)
                    b.faceInset = metrics.face
                    // Shift applies to letters only — on the number/symbol planes
                    // it would uppercase things like the "kr" currency key.
                    b.isShifted = shiftShown(on: key)
                    // Keys only draw; the panel handles every touch over the key
                    // area itself (see "touch handling" below).
                    b.isUserInteractionEnabled = false
                    v = b
                }
                h.addArrangedSubview(v)
                let m = key.width / refKey.width
                if let ref = reference {
                    v.widthAnchor.constraint(equalTo: ref.widthAnchor, multiplier: m).isActive = true
                } else if key.action == .gap {
                    pending.append((v, m))
                } else {
                    reference = v
                    for (g, gm) in pending {
                        g.widthAnchor.constraint(equalTo: v.widthAnchor, multiplier: gm).isActive = true
                    }
                }
            }
            h.isUserInteractionEnabled = false
            rowsStack.addArrangedSubview(h)
        }
        // Place the new keys now, not on the next frame: a tap straight after
        // "ABC" otherwise found every key without a position and typed the
        // first one, "q".
        if window != nil { layoutIfNeeded() }
    }

    /// Caps lock's own key shows only caps lock; every other key shows shift.
    private func shiftShown(on key: Key) -> Bool {
        key.action == .capsLock ? capsLock : shiftAppliesToKeys
    }

    private func refreshShiftState() {
        for case let h as UIStackView in rowsStack.arrangedSubviews {
            for case let b as KeyButton in h.arrangedSubviews { b.isShifted = shiftShown(on: b.key) }
        }
    }

    // MARK: - spelling

    /// Spelling search costs ~15 ms — too much between the keystrokes of a
    /// fast typist, where it made letters feel missed ("qanorippamita": every
    /// key after "qanori" ran it). So it waits for a pause, runs off the main
    /// thread, and is shown only if the text is still what it was computed for.
    private var correctionTask: Task<Void, Never>?

    private func showCorrectionsLater(for word: String, sentenceStart: Bool,
                                      replacingPrevious: Bool, context: String) {
        correctionTask?.cancel()
        guard let predictor else { return }
        correctionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let fixes = await Task.detached(priority: .userInitiated) {
                predictor.corrections(of: word, sentenceStart: sentenceStart, limit: 3)
            }.value
            guard !Task.isCancelled, let self, self.lastContext == context,
                  self.suggestionTouch == nil else { return }
            let shown = self.activeLexicon?.demoteUndone(fixes) ?? fixes
            guard !shown.isEmpty else { return }
            self.suggestionBar.show(replacingPrevious
                ? shown.map { var c = $0; c.replacesPrevious = true; return c }
                : shown)
        }
    }

    // MARK: - learning

    /// The word just finished (the one before the cursor), learned as typed.
    private func learnFinishedWord() {
        let ctx = lastContext ?? target?.contextBefore ?? ""
        let w = Self.currentWord(in: ctx)
        guard !w.isEmpty else { return }
        learn(w, before: String(ctx.dropLast(w.count)), weight: 1)
    }

    /// Learns `word` if learning is on, the field allows it, and the analyser
    /// accepts the word — so typos, codes and addresses are never stored.
    private func learn(_ word: String, before: String, weight: Double) {
        guard let lex = activeLexicon, let predictor, target?.allowsLearning == true else { return }
        let start = Self.shouldCapitalise(after: before)
        if let form = predictor.learnableForm(word, sentenceStart: start) {
            lex.learn(form, weight: weight)
        } else if let form = predictor.unknownForm(word, sentenceStart: start) {
            // Not in the analyser: learned too, but only offered — and left
            // alone by spell-check — once typed three times.
            lex.learn(form, weight: weight, unknown: true)
        }
    }

    /// A word the analyser rejects but the user evidently means (typed often).
    private func userKnows(_ word: String, sentenceStart: Bool) -> Bool {
        guard let lex = activeLexicon,
              let form = predictor?.unknownForm(word, sentenceStart: sentenceStart) else { return false }
        return lex.knows(form)
    }

    // MARK: - emoji

    /// The emoji panel takes the keys' place. Created on first use: most
    /// sessions never open it, and the keyboard's memory budget is small.
    private func showEmoji() {
        rowsStack.isHidden = true
        hidePreview(animated: false)
        let v = emojiView ?? makeEmojiView()
        v.isDrawer = false
        v.layer.removeAllAnimations()                  // a drawer still sliding away
        v.transform = .identity
        v.isHidden = false
        v.reload()
    }

    /// Holding the emoji key slides the emoji up from the bottom for one
    /// pick, which types it and slides back down to the same keys. A tap
    /// still opens the page that stays open.
    private var emojiDrawerShown = false

    private func armEmoji(_ k: HeldKey) {
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed else { return }
                k.committed = true                   // the hold opens the drawer: no plane switch
                k.button.isHighlighted = false
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.showEmojiDrawer()
            }
        }
    }

    private func showEmojiDrawer() {
        guard !emojiDrawerShown, plane != .emoji else { return }
        hideNumpad(animated: false)
        hideClipboard(animated: false)
        hidePreview(animated: false)
        let v = emojiView ?? makeEmojiView()
        v.isDrawer = true
        v.isHidden = false
        bringSubviewToFront(v)
        layoutIfNeeded()
        v.reload()
        v.transform = CGAffineTransform(translationX: 0, y: v.bounds.height)   // start just below the keyboard
        emojiDrawerShown = true
        log("emoji drawer open")
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            v.transform = .identity
        }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction]) {
            self.rowsStack.alpha = 0
        }
    }

    private func hideEmojiDrawer(animated: Bool) {
        guard emojiDrawerShown, let v = emojiView else { return }
        emojiDrawerShown = false
        guard animated else {
            v.layer.removeAllAnimations(); rowsStack.layer.removeAllAnimations()
            v.transform = .identity; v.isHidden = true
            rowsStack.alpha = 1
            return
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
            v.transform = CGAffineTransform(translationX: 0, y: v.bounds.height)
        } completion: { _ in
            // The page may have been opened meanwhile.
            guard !self.emojiDrawerShown, self.plane != .emoji else { return }
            v.isHidden = true
            v.transform = .identity
        }
        UIView.animate(withDuration: 0.16, delay: 0.06, options: [.allowUserInteraction]) {
            self.rowsStack.alpha = 1
        }
    }

    private func makeEmojiView() -> EmojiView {
        let v = EmojiView()
        v.onInsert = { [weak self] e in
            guard let self else { return }
            self.hideEmojiDrawer(animated: true)     // nothing when it is the page
            self.target?.insert(e)
            self.lastKeyWasSpace = false
            self.refresh(context: self.target?.contextBefore ?? "", applyAutoCap: true)
        }
        v.onBackspace = { [weak self] in self?.deleteBackward() }
        v.onLog = { [weak self] e in self?.log(e) }
        v.onLetters = { [weak self] in
            guard let self else { return }
            if self.emojiDrawerShown { return self.hideEmojiDrawer(animated: true) }
            self.plane = .letters
            self.rebuildKeys()
        }
        v.onFeedback = { [weak self] in
            guard let self else { return }
            if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
            self.clickSound.play(.key)
        }
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: rowsStack.topAnchor),
            v.leadingAnchor.constraint(equalTo: leadingAnchor),
            v.trailingAnchor.constraint(equalTo: trailingAnchor),
            v.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        emojiView = v
        return v
    }

    // MARK: - clipboard

    /// The clipboard key and its history; nil leaves the key out (the app's
    /// switch).
    public var clipboard: ClipboardHistory? {
        didSet {
            clipboardChanged()
            guard (clipboard == nil) != (oldValue == nil) else { return }
            rebuildKeys()
        }
    }
    /// iOS lets a keyboard use the clipboard only with Full Access.
    public var clipboardAccess = true
    public var clipboardTexts = ClipboardTexts(title: "", empty: "", needsFullAccess: "", denied: "", clear: "")
    private var clipboardView: ClipboardView?
    /// The clipboard as last read (its change count): opening the history again
    /// does not read — and iOS does not ask about — the same text twice.
    /// Kept between uses, so a text that ran out does not come back the next
    /// time the keyboard starts.
    private var clipboardSeen: Int? {
        get { UserDefaults.standard.object(forKey: "allaat.clipboardSeen") as? Int }
        set { UserDefaults.standard.set(newValue, forKey: "allaat.clipboardSeen") }
    }
    /// There was text on the clipboard, but reading it was refused.
    private var clipboardDenied = false

    /// Tap: copies the selected text, or pastes when nothing is selected.
    private func copyOrPaste(_ b: KeyButton) {
        if clipboardShown { return hideClipboard(animated: true) }
        guard clipboardAccess else { return showClipboard() }
        let board = UIPasteboard.general
        if let s = target?.selectedText, !s.isEmpty {
            board.string = s
            clipboardSeen = board.changeCount
            if target?.keepsClipboard == true { clipboard?.add(s); clipboardChanged() }
            b.flash(symbol: "checkmark")
            log("clipboard: copied")
            return
        }
        guard let s = readClipboard() else { return showClipboard() }
        paste(s)
        log("clipboard: pasted")
    }

    /// The clipboard's text, also put in the history unless the field or the
    /// app it was copied in (a password manager) says it is sensitive. iOS
    /// may ask the user first; nil if they decline or there is no text.
    private func readClipboard() -> String? {
        let board = UIPasteboard.general
        clipboardDenied = false
        guard board.hasStrings || board.hasURLs else { return nil }
        let concealed = !Set(board.types).isDisjoint(with: [
            "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"])
        let text = board.string ?? board.url?.absoluteString
        clipboardSeen = board.changeCount
        guard let text, !text.isEmpty else { clipboardDenied = text == nil; return nil }
        if !concealed, target?.keepsClipboard == true { clipboard?.add(text); clipboardChanged() }
        return text
    }

    private func paste(_ s: String) {
        target?.insert(s)
        lastKeyWasSpace = false
        refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
    }

    private func armClipboard(_ k: HeldKey) {
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed else { return }
                k.committed = true                   // the hold opens the history: no copy or paste
                k.button.isHighlighted = false
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.showClipboard()
            }
        }
    }

    private var clipboardShown = false

    /// Room for a few words, while the keys left of the middle stay in view.
    private var clipboardWidth: CGFloat { min(bounds.width * 0.55, 380) }

    /// Beside the keys, or waiting just off the left edge.
    private func placeClipboard() {
        guard let v = clipboardView else { return }
        let w = clipboardWidth, f = rowsStack.bounds
        v.bounds = CGRect(x: 0, y: 0, width: w, height: f.height)
        v.center = CGPoint(x: clipboardShown ? w / 2 : -w / 2, y: rowsStack.center.y)
        placeKeys()
    }

    /// Slides the clipboard history in from the left; the keys move right to
    /// make room, as they move left for the number pad.
    private func showClipboard() {
        guard !clipboardShown else { return }
        hideNumpad(animated: false)
        let v = clipboardView ?? makeClipboardView()
        clipboardView = v
        v.isHidden = false
        reloadClipboard()
        placeClipboard()                               // start just off the left edge
        v.layoutIfNeeded()
        clipboardShown = true
        log("clipboard open")
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.placeClipboard()
        }
        // What is on the clipboard now, if it is new. After the slide, so the
        // history is already there if iOS asks for permission.
        guard clipboardAccess, target?.keepsClipboard == true,
              UIPasteboard.general.changeCount != clipboardSeen else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.clipboardShown else { return }
            _ = self.readClipboard()
            self.reloadClipboard()
        }
    }

    private func hideClipboard(animated: Bool) {
        guard clipboardShown, let v = clipboardView else { return }
        clipboardShown = false
        let slide = { self.placeClipboard() }
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .allowUserInteraction],
                           animations: slide) { _ in if !self.clipboardShown { v.isHidden = true } }
        } else {
            slide(); v.isHidden = true
        }
    }

    /// Erases each text when its time is up, also while the history is open.
    private var clipboardTimer: Timer?
    private func clipboardChanged() {
        clipboardTimer?.invalidate(); clipboardTimer = nil
        _ = clipboard?.items()                         // erase what has already run out
        guard let next = clipboard?.nextExpiry else { return }
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: max(next.timeIntervalSinceNow, 0) + 0.1,
                                              repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.clipboardChanged()
                self.clipboardDenied = false       // an old refusal is not why it is empty now
                if self.clipboardShown { self.reloadClipboard() }
            }
        }
    }

    private func reloadClipboard() {
        clipboardView?.show(clipboard?.items().map(\.text) ?? [], fullAccess: clipboardAccess,
                            denied: clipboardDenied)
    }

    private func makeClipboardView() -> ClipboardView {
        let v = ClipboardView(texts: clipboardTexts, theme: theme)
        v.onInsert = { [weak self] s in self?.paste(s); self?.hideClipboard(animated: true) }
        v.onRemove = { [weak self] s in self?.clipboard?.remove(s); self?.reloadClipboard() }
        v.onClear = { [weak self] in self?.clipboard?.clear(); self?.reloadClipboard() }
        v.onClose = { [weak self] in self?.hideClipboard(animated: true) }
        v.onFeedback = { [weak self] in
            guard let self else { return }
            if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
            self.clickSound.play(.key)
        }
        addSubview(v)
        return v
    }

    // MARK: - space bar caption

    /// The keyboard's name on the space bar when it appears, fading away as
    /// on the system keyboard.
    public static let spaceCaption = "allaannarit"
    /// …which settles into the corner as the language code (ISO 639-1 kl).
    public static let languageCode = "KL"

    private var spaceKey: KeyButton? { allKeyButtons.first { $0.key.action == .space } }

    public func showSpaceCaption() {
        layoutIfNeeded()
        spaceKey?.showHint(Self.spaceCaption, settleTo: Self.languageCode)
    }

    // MARK: - input

    /// The enlarged character bubble above a pressed key, as on the system
    /// keyboard. It cannot rise above the top of the extension's own view, so
    /// for the top row it overlaps the suggestion strip instead.
    private func makePreviewBubble() -> UIView {
        previewLabel.font = .systemFont(ofSize: 32, weight: .regular)
        previewLabel.textAlignment = .center
        previewLabel.textColor = .label
        // Solid even with glass keys: a glass bubble moved to a new key on
        // every letter had its glass re-rendered each time.
        let v = UIView()
        v.backgroundColor = KeyboardColors.popup
        v.layer.cornerRadius = usesGlass ? 14 : 10
        v.layer.cornerCurve = .continuous
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOpacity = 0.3
        v.layer.shadowRadius = 4
        v.layer.shadowOffset = CGSize(width: 0, height: 2)
        v.addSubview(previewLabel)
        let bubble: UIView = v
        bubble.isUserInteractionEnabled = false
        bubble.alpha = 0
        addSubview(bubble)
        return bubble
    }

    private func showPreview(for button: KeyButton) {
        guard button.key.isCharacter else { return hidePreview(animated: false) }
        let text = button.visibleText
        guard !text.isEmpty else { return }
        let bubble = previewBubble ?? makePreviewBubble()
        previewBubble = bubble

        let keyFrame = button.convert(button.bounds, to: self).insetBy(dx: button.faceInset.width, dy: button.faceInset.height)
        let w = max(keyFrame.width + 18, 46), h = min(54, keyFrame.minY + 4)   // no room above the top row
        let x = min(max(keyFrame.midX - w / 2, 2), bounds.width - w - 2)
        bubble.layer.removeAllAnimations()
        bubble.transform = .identity
        bubble.frame = CGRect(x: x, y: max(keyFrame.minY - h + 4, 0), width: w, height: h)
        previewLabel.frame = bubble.bounds
        previewLabel.text = text
        bringSubviewToFront(bubble)
        // Appear instantly: an entrance animation reads as input lag when
        // typing fast. Only the exit fades.
        bubble.alpha = 1
    }

    private func hidePreview(animated: Bool = true) {
        guard let bubble = previewBubble, bubble.alpha > 0 else { return }
        guard animated else { bubble.alpha = 0; return }
        UIView.animate(withDuration: 0.08, delay: 0.02,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            bubble.alpha = 0
        }
    }

    // MARK: - touch handling
    //
    // One handler for the whole key area instead of a button per key. Per-key
    // controls drop letters when typing fast: a touch that drifts off its key,
    // or that iOS cancels for its own edge gestures, simply never fires. Here
    // every touch is mapped to the nearest key, so the gaps between keys count
    // too, and every touch that goes down produces its key exactly once.

    @MainActor private final class HeldKey {
        let button: KeyButton
        var committed = false
        /// Fires after a hold on a key with alternates (a → å, o → ø).
        var longPress: Timer?
        /// The highlighted alternate while the popup is open; nil otherwise.
        var alternate: Int?
        init(_ b: KeyButton) { button = b }
    }
    /// Touches currently down on keys, in the order they went down.
    private var held: [(touch: UITouch, key: HeldKey)] = []

    /// Swipe to type (the app's switch).
    public var swipeEnabled = true
    /// The key-click sound (the app's choice; see KeyClick).
    public var clickSound: KeyClick = .system { didSet { clickSound.preload() } }
    /// Offer town and settlement names early (the app's switch; see PlaceNames).
    public var placeNamesEnabled = true
    /// Digits 1–0 above the letters (the app's switch). The host makes the
    /// keyboard a row taller (preferredHeight).
    public var numberRow = false {
        didSet { if numberRow != oldValue && plane == .letters { rebuildKeys() } }
    }
    /// Suggest the intended word despite one slip (the app's switch; see Slips.swift).
    public var forgiveSlips = true
    /// The suggestion just picked, until the next key: deleting it at once
    /// counts as "not this one" (PersonalLexicon.undoPick).
    private var justPicked: String?
    /// The touch that may turn into a swipe — the only key down, on a letter —
    /// with the points it has passed, and whether it has become one.
    private var swipe: (touch: UITouch, points: [CGPoint], active: Bool)?
    private var trail: CAShapeLayer?
    /// The word the last swipe typed, while the cursor is still right after
    /// it: the next delete removes all of it, as on the system keyboard.
    private var swipedWord: String?
    private var swipeTask: Task<Void, Never>?

    /// The space bar held down and turned into a trackpad: its touch, and
    /// the position the cursor last moved from (x for characters, y for
    /// lines).
    private var trackpad: (touch: UITouch, anchorX: CGFloat, anchorY: CGFloat)?
    /// The text around the cursor as the trackpad last read it, the
    /// cursor's place in it, and the column a run of up/down moves keeps
    /// (reset by a sideways move). Kept rather than re-read after every move,
    /// because apps update what they share with the keyboard only a moment
    /// after the cursor moves.
    private var trackText: (text: [Character], pos: Int, column: Int?)?
    /// Finger travel per character of cursor movement.
    private static let trackpadStep: CGFloat = 8
    /// Finger travel per line of cursor movement, up or down.
    private static let trackpadLineStep: CGFloat = 26

    /// A touch on the suggestion strip: the slot it is on, and the words the
    /// strip showed when it went down — that is what the user is picking from,
    /// even if a rolled-over letter changes the predictions meanwhile. `live`
    /// turns false if the finger is dragged well down into the keys.
    private var suggestionTouch: (touch: UITouch, slot: Int, live: Bool, words: [Suggestion])?
    /// The strip is not redrawn under a finger; a skipped update is replayed.
    private var barUpdatePending = false

    private var allKeyButtons: [KeyButton] {
        let stacks = [rowsStack] + (numpadShown ? [numpad].compactMap { $0 } : [])
        return stacks.flatMap { $0.arrangedSubviews }
            .flatMap { ($0 as? UIStackView)?.arrangedSubviews ?? [] }
            .compactMap { $0 as? KeyButton }
    }

    /// The key whose frame is closest to `p` (distance 0 when inside it).
    private func nearestKey(to p: CGPoint) -> KeyButton? {
        var best: KeyButton?, bestD = CGFloat.greatestFiniteMagnitude
        for b in allKeyButtons {
            let f = b.convert(b.touchBounds, to: self)
            let dx = max(f.minX - p.x, 0, p.x - f.maxX)
            let dy = max(f.minY - p.y, 0, p.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = b }
        }
        return best
    }

    // MARK: - timing

    /// Main-thread time spent handling key touches, for the app's readout:
    /// real numbers from the device instead of guesses about lag.
    public private(set) var keyTiming = (keys: 0, totalMs: 0.0, worstMs: 0.0)
    public func resetKeyTiming() { keyTiming = (0, 0, 0); touchLog = []; logStart = CACurrentMediaTime() }

    /// Recent touch events for the app's touch check — event kinds and
    /// timing only, never which key or letter, so it reveals nothing typed.
    /// "same" marks a tap on the same key as the one before (double letters).
    public private(set) var touchLog: [String] = []
    private var logStart = CACurrentMediaTime()
    private weak var lastDownKey: KeyButton?
    private func log(_ event: String) {
        touchLog.append(String(format: "%6.0f ms  ", (CACurrentMediaTime() - logStart) * 1000) + event)
        if touchLog.count > 80 { touchLog.removeFirst(touchLog.count - 80) }
    }
    private func measure(_ work: () -> Void) {
        let t0 = CACurrentMediaTime()
        work()
        let ms = (CACurrentMediaTime() - t0) * 1000
        keyTiming.keys += 1
        keyTiming.totalMs += ms
        keyTiming.worstMs = max(keyTiming.worstMs, ms)
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        measure { handleBegan(touches) }
    }

    private func handleBegan(_ touches: Set<UITouch>) {
        guard deleteSlide?.sliding != true else { return }   // one finger is deleting
        for t in touches {
            let p = t.location(in: self)
            // Rollover: a new touch going down commits any character key still
            // held, in press order — exactly what the system keyboard does, and
            // what keeps fast typing both complete and correctly ordered. This
            // includes a touch on the suggestion strip, so a word picked
            // mid-roll still gets its last letter first.
            func rollOver() {
                for h in held where !h.key.committed && Self.rollsOver(h.key.button.key) {
                    settle(h.key)
                }
            }
            // The strip zone takes a touch only when it has something to pick.
            // A fast tap landing a little high on the top row (q–p) used to
            // fall in here and, with the strip empty (common right after a
            // space), be dropped — the letter simply never appeared.
            // Mid-word, a tap just above the top row within a moment of the
            // last key is a fast typist's letter, not a suggestion pick —
            // otherwise a high "e" inserts a whole predicted word. That band
            // is kept narrow (10 pt of the strip): at 20 pt it took
            // real picks, since thumbs land a little below what they aim at
            // (Android's LatinIME measures the same and corrects for it).
            let keysTop = rowsStack.convert(rowsStack.bounds, to: self).minY
            let now = CACurrentMediaTime()
            let typingFast = now - lastKeyDown < 0.3 && p.y >= keysTop - (metrics.strip < 40 ? 6 : 10)
            if p.y < keysTop {
                // Where strip-area touches land and what they became, so a
                // missed pick can be explained from the app's Touch check.
                log(String(format: "strip area: %.0f pt above keys, %.0f ms after key, strip changed %.0f ms before%@",
                           keysTop - p.y, (now - lastKeyDown) * 1000,
                           (now - suggestionBar.changedAt) * 1000,
                           suggestionBar.shown.isEmpty ? ", strip empty" : ""))
            }
            // The faces start `face.height` below the row's top, so all but the
            // last points above it belong to the strip, which is low on iPhone.
            if p.y < keysTop - (metrics.strip < 40 ? 1 : 6), !suggestionBar.shown.isEmpty, suggestionTouch == nil, !typingFast {
                guard let i = suggestionBar.slot(at: convert(p, to: suggestionBar).x) else { continue }
                log("down → suggestion strip")
                suggestionTouch = (t, i, true, suggestionBar.shown)
                rollOver()
                suggestionBar.setHighlighted(i, true)
                if hapticsEnabled { haptics.impactOccurred(); haptics.prepare() }
                clickSound.play(.key)
                continue
            }
            if touchpadShown {                       // a new stroke; the keys are under it
                if trackpad == nil { startTrackpad(t) }
                continue
            }
            guard let b = nearestKey(to: p) else { log("down → no key"); continue }
            log("down" + (b === lastDownKey ? " same-key" : "") + (b.key.isCharacter ? "" : " (function key)"))
            lastDownKey = b
            lastKeyDown = CACurrentMediaTime()
            rollOver()
            let k = HeldKey(b)
            held.append((t, k))
            press(b)
            armLongPress(k)
            if swipeEnabled, plane == .letters, held.count == 1, swipe == nil, Self.isSwipeLetter(b.key) {
                swipe = (t, [p], false)
            } else if let s = swipe, !s.active {
                swipe = nil                          // a second key down: typing, not swiping
            }
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if let s = suggestionTouch, s.touch === t {
                trackSuggestion(t)
                continue
            }
            if let s = swipe, s.touch === t {
                trackSwipe(t, event)
                if swipe?.active == true { continue }
            }
            if trackpad?.touch === t { trackCursor(t); continue }
            if deleteSlide?.touch === t { trackDelete(t); continue }
            guard let i = held.firstIndex(where: { $0.touch === t }), !held[i].key.committed else { continue }
            let p = t.location(in: self)
            if held[i].key.alternate != nil { trackAlternates(held[i].key, at: p); continue }
            let current = held[i].key.button
            // Switch key only once the finger is clearly inside another one, so
            // the normal drift of a quick tap never changes the letter.
            guard current.key.isCharacter,
                  !current.convert(current.bounds, to: self).insetBy(dx: -4, dy: -4).contains(p),
                  let other = nearestKey(to: p), other !== current, other.key.isCharacter,
                  other.convert(other.bounds, to: self).contains(p) else { continue }
            current.isHighlighted = false
            held[i].key.longPress?.invalidate()
            let k = HeldKey(other)
            held[i] = (t, k)
            other.isHighlighted = true
            showPreview(for: other)
            armLongPress(k)
        }
    }

    /// A suggestion touch follows the finger across slots; dragged well down
    /// into the keys it lets go, as a system button does.
    private func trackSuggestion(_ t: UITouch) {
        guard var s = suggestionTouch else { return }
        let p = t.location(in: self)
        let live = p.y < suggestionBar.frame.maxY + 40
        let slot = live ? (suggestionBar.slot(at: convert(p, to: suggestionBar).x) ?? s.slot) : s.slot
        if slot != s.slot || live != s.live {
            suggestionBar.setHighlighted(s.slot, false)
            if live { suggestionBar.setHighlighted(slot, true) }
            s.slot = slot; s.live = live
            suggestionTouch = s
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        measure { finish(touches) }
    }

    /// iOS cancels touches it claims for its own gestures (edges, bottom bar).
    /// The key or suggestion was genuinely pressed, so it still counts.
    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        log("CANCELLED by iOS ×\(touches.count)")
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        for t in touches {
            if let s = swipe, s.touch === t {
                swipe = nil
                if s.active { endSwipe(s.points) }   // its key is marked committed: no letter
            }
            if trackpad?.touch === t {
                endTrackpad()
                // A later stroke on the open touchpad holds no key. (The
                // first one's space is marked committed: no space.)
                if !held.contains(where: { $0.touch === t }) { continue }
            }
            if let s = suggestionTouch, s.touch === t {
                suggestionTouch = nil
                suggestionBar.setHighlighted(s.slot, false)
                if s.live && s.slot < s.words.count {
                    barUpdatePending = false
                    accept(s.words[s.slot])
                } else if barUpdatePending {
                    barUpdatePending = false
                    lastContext = nil
                    refresh(context: target?.contextBefore ?? "", applyAutoCap: false)
                }
                continue
            }
            guard let i = held.firstIndex(where: { $0.touch === t }) else { log("up → unknown touch"); continue }
            let k = held.remove(at: i).key
            if k.button.key.action == .backspace {
                backspaceTimer?.invalidate(); backspaceTimer = nil
                endDeleteSlide()
            }
            settle(k)
        }
        if held.isEmpty { hidePreview() }
    }

    /// Commits a held key exactly once: its highlighted alternate if the
    /// long-press popup is open, the key itself otherwise.
    private func settle(_ k: HeldKey) {
        k.longPress?.invalidate(); k.longPress = nil
        k.button.isHighlighted = false
        guard !k.committed else { return }
        log("  committed")
        k.committed = true
        if let a = k.alternate {
            k.alternate = nil
            hideAlternates()
            // Sliding well away from the popup cancels, as on the system keyboard.
            if a >= 0 {
                let c = k.button.key.alternates[a]
                insertCharacter(c, keepCase: c == "ß")
            }
            return
        }
        commit(k.button)
    }

    // MARK: - number pad

    /// Holding 123 slides a number pad in from the right; the letters move
    /// left to make room and stay usable. A tap on 123 still switches to the
    /// number plane.
    private var numpad: UIStackView?
    private var numpadShown = false

    /// Width of the pad: three digit columns at a letter key's pitch, a
    /// little wider so digits are easy to hit.
    private var numpadWidth: CGFloat {
        let pitch = rowsStack.arrangedSubviews.first.map { $0.bounds.width / 10 } ?? 40
        return pitch * 3 * 1.15
    }

    private func armNumpad(_ k: HeldKey) {
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed else { return }
                k.committed = true                   // the hold opens the pad: no plane switch
                k.button.isHighlighted = false
                self.hidePreview(animated: false)
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.showNumpad()
            }
        }
    }

    private func makeNumpad() -> UIStackView {
        let v = UIStackView()
        v.axis = .vertical
        v.distribution = .fillEqually
        v.isUserInteractionEnabled = false
        for row in Layout.numpad(calculatorOrder: calculatorOrder) {
            let h = UIStackView()
            h.axis = .horizontal
            h.distribution = .fillEqually
            h.isUserInteractionEnabled = false
            for key in row {
                let b = KeyButton(key: key, theme: theme)
                b.isUserInteractionEnabled = false
                h.addArrangedSubview(b)
            }
            v.addArrangedSubview(h)
        }
        addSubview(v)
        return v
    }

    /// Remakes the slide-in pad in place (after its order changed).
    private func rebuildNumpad() {
        guard let old = numpad else { return }
        old.removeFromSuperview()
        let pad = makeNumpad()
        numpad = pad
        placeNumpad()
    }

    private func placeNumpad() {
        guard let pad = numpad else { return }
        let w = numpadWidth, f = rowsStack.frame
        pad.bounds = CGRect(x: 0, y: 0, width: w, height: f.height)
        pad.center = CGPoint(x: bounds.width + (numpadShown ? -w / 2 : w / 2), y: f.midY)
        placeKeys()
    }

    /// The keys, moved aside for the number pad or the clipboard history.
    private func placeKeys() {
        let x = numpadShown ? -numpadWidth : clipboardShown ? clipboardWidth : 0
        rowsStack.transform = CGAffineTransform(translationX: x, y: 0)
    }

    private func showNumpad() {
        guard !numpadShown, plane == .letters else { return }
        hideClipboard(animated: false)
        let pad = numpad ?? makeNumpad()
        numpad = pad
        pad.isHidden = false
        placeNumpad()                                  // start just off the right edge
        pad.layoutIfNeeded()
        numpadShown = true
        log("numpad open")
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.placeNumpad()
        }
    }

    private func hideNumpad(animated: Bool) {
        guard numpadShown, let pad = numpad else { return }
        numpadShown = false
        let slide = { self.placeNumpad() }
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .allowUserInteraction],
                           animations: slide) { _ in if !self.numpadShown { pad.isHidden = true } }
        } else {
            slide(); pad.isHidden = true
        }
    }

    public override func layoutSubviews() {
        updateMetrics()                          // turned sideways, or upright again
        super.layoutSubviews()
        // Keep the pad (and the shifted letters) in place on rotation.
        if numpad != nil { placeNumpad() }
        if clipboardView != nil { placeClipboard() }
        if touchpad != nil { placeTouchpad() }
    }

    // MARK: - delete slider

    /// Holding delete turns its row into a slider (see DeleteSlider). Held
    /// still, it goes on deleting letter by letter; slid to the left it
    /// deletes a word at a time, and slid back it puts them back, up to the
    /// text as it was when the key went down. A keyboard cannot cross words
    /// out in the app's own text, so the strip shows them crossed out.
    private struct DeleteSlide {
        let touch: UITouch
        /// The text before the cursor at the start, and how much of its end
        /// is deleted now. Kept here: apps report changes only a moment later.
        let text: [Character]
        var deleted: Int
        let stops: [Int]
        var sliding = false
        /// Where the finger was at the start, and the words gone when the
        /// slide began.
        let anchorX: CGFloat
        var base = 0, step = 0
        /// The furthest stop the finger can reach, and its travel per word.
        let last: Int
        let stepWidth: CGFloat
        /// The delete key's centre, where the knob starts.
        let keyX: CGFloat
        let row: UIView
    }
    private var deleteSlide: DeleteSlide?
    private var deleteSlider: DeleteSlider?
    /// The end of the text while sliding, what is deleted crossed out.
    private let deletedLabel = UILabel()

    private func beginDeleteSlide(textAtPress: String) {
        guard let h = held.first(where: { $0.key.button.key.action == .backspace }),
              let row = h.key.button.superview else { return }
        let now = target?.contextBefore ?? ""
        // The press has deleted a letter, or a selection, or a swiped word.
        let text = Array(textAtPress.hasPrefix(now) ? textAtPress : now)
        let stops = DeleteSteps.stops(in: text)
        guard !now.isEmpty, stops.count > 1 else { return }

        // The key's row; not across what else is in it on the slide-in pad.
        let frame = row.convert(row.bounds, to: self)
        let key = h.key.button.convert(h.key.button.bounds, to: self)
        let room = key.midX - frame.minX - key.width / 2
        let step = min(max(room / CGFloat(stops.count - 1), 16), 72)
        let last = min(stops.count - 1, Int(room / step + 0.01))
        guard last > 0 else { return }
        let s = DeleteSlide(touch: h.touch, text: text, deleted: text.count - now.count, stops: stops,
                            anchorX: h.touch.location(in: self).x, last: last, stepWidth: step,
                            keyX: key.midX - frame.minX, row: row)
        deleteSlide = s

        let v = deleteSlider ?? {
            let v = DeleteSlider(theme: theme)
            v.alpha = 0
            addSubview(v)
            deleteSlider = v
            deletedLabel.alpha = 0
            deletedLabel.textAlignment = .center
            deletedLabel.lineBreakMode = .byTruncatingHead
            addSubview(deletedLabel)
            return v
        }()
        v.frame = frame
        bringSubviewToFront(v)
        v.inset = metrics.face
        v.prepare(key: key.offsetBy(dx: -frame.minX, dy: -frame.minY), step: step, words: last,
                  sentences: Set((1...last).filter { DeleteSteps.endsSentence(text, deleting: stops[$0]) }))
        deletedLabel.frame = suggestionBar.frame.insetBy(dx: 12, dy: 0)
        showDeleted(s)
        UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            v.alpha = 1
            row.alpha = 0
            self.deletedLabel.alpha = 1
            self.suggestionBar.alpha = 0
        }
        if hapticsEnabled { haptics.impactOccurred(); haptics.prepare() }
        log("delete slider")
    }

    /// Held still: letter by letter, as before.
    private func repeatDelete() {
        guard deleteSlide?.sliding != true else { return }
        deleteBackward()
        guard var s = deleteSlide else { return }
        guard s.deleted < s.text.count else { return endDeleteSlide() }   // past the text it knows
        s.deleted += 1
        deleteSlide = s
        showDeleted(s)
    }

    private func trackDelete(_ t: UITouch) {
        guard var s = deleteSlide else { return }
        let dx = s.anchorX - t.location(in: self).x
        if !s.sliding {
            guard abs(dx) > 8 else { return }
            s.sliding = true
            // Go on from the word the deleting has reached; the letters gone
            // from the next one come back.
            s.base = min(s.stops.lastIndex { $0 <= s.deleted } ?? 0, s.last)
            s.step = -1
        }
        deleteSlider?.moveKnob(to: s.keyX - min(dx, CGFloat(s.last - s.base) * s.stepWidth))
        // To the right there is little room beside the key: the words
        // already gone share it.
        let width = dx >= 0 ? s.stepWidth
            : min(s.stepWidth, max(bounds.width - 6 - s.anchorX, 12) / CGFloat(max(s.base, 1)))
        let step = min(max(s.base + Int((dx / width).rounded()), 0), s.last)
        guard step != s.step else { deleteSlide = s; return }
        s.step = step
        let want = s.stops[step]
        if want > s.deleted {
            for _ in 0..<(want - s.deleted) { target?.deleteBackward() }
        } else if want < s.deleted {
            let n = s.text.count
            target?.insert(String(s.text[(n - s.deleted)..<(n - want)]))
        }
        s.deleted = want
        deleteSlide = s
        // Known already: the app's own report of it needs no new suggestions.
        lastContext = String(s.text.dropLast(want))
        showDeleted(s)
        if hapticsEnabled {
            haptics.impactOccurred(intensity: DeleteSteps.endsSentence(s.text, deleting: want) ? 1 : 0.5)
            haptics.prepare()
        }
    }

    private func showDeleted(_ s: DeleteSlide) {
        func line(_ c: some Sequence<Character>) -> String { String(c.map { $0.isNewline ? " " : $0 }) }
        let font = UIFont.systemFont(ofSize: 17)
        let out = NSMutableAttributedString(string: line(s.text.dropLast(s.deleted).suffix(60)),
                                            attributes: [.font: font, .foregroundColor: UIColor.label])
        out.append(NSAttributedString(string: line(s.text.suffix(s.deleted)), attributes: [
            .font: font, .foregroundColor: UIColor.secondaryLabel,
            .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: UIColor.systemRed]))
        deletedLabel.attributedText = out
        deletedLabel.lineBreakMode = .byTruncatingHead
        deletedLabel.textAlignment = .center
    }

    private func endDeleteSlide() {
        guard let s = deleteSlide else { return }
        deleteSlide = nil
        UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.deleteSlider?.alpha = 0
            s.row.alpha = 1
            self.deletedLabel.alpha = 0
            self.suggestionBar.alpha = 1
        }
        guard s.sliding else { return }
        log("delete slider end")
        lastKeyWasSpace = false
        lastContext = nil
        refresh(context: String(s.text.dropLast(s.deleted)), applyAutoCap: true)
    }

    // MARK: - space-bar trackpad

    /// Holding the space bar slides a touchpad down over the keys, and the
    /// same finger moves the cursor, as on the system keyboard; lifting it
    /// after that brings the keys back. Lifted without moving, the touchpad
    /// stays, for as many strokes as it takes, until its arrow is tapped.
    /// Sliding sideways moves it a character at a time; sliding up or down
    /// moves it a line (see CursorLines — third-party keyboards can move it
    /// only by characters, so lines are worked out from the text).
    private func armTrackpad(_ k: HeldKey) {
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed,
                      let t = self.held.first(where: { $0.key === k })?.touch else { return }
                k.committed = true                   // the hold moves the cursor: no space
                k.button.isHighlighted = false
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.showTouchpad()
                self.startTrackpad(t)
            }
        }
    }

    private var touchpad: TouchpadView?
    private var touchpadShown = false
    /// Whether the finger that opened the touchpad has moved the cursor.
    private var trackpadMoved = false

    private func placeTouchpad() {
        touchpad?.frame = CGRect(x: 0, y: rowsStack.center.y - rowsStack.bounds.height / 2,
                                 width: bounds.width, height: rowsStack.bounds.height)
    }

    private func showTouchpad() {
        guard !touchpadShown else { return }
        hideNumpad(animated: false)
        hideClipboard(animated: false)
        hidePreview(animated: false)
        let v = touchpad ?? {
            let v = TouchpadView(theme: theme)
            v.onClose = { [weak self] in
                guard let self else { return }
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.clickSound.play(.key)
                self.hideTouchpad(animated: true)
            }
            addSubview(v)
            touchpad = v
            return v
        }()
        v.isHidden = false
        bringSubviewToFront(v)
        placeTouchpad()
        v.layoutIfNeeded()
        v.place(down: false)
        touchpadShown = true
        log("touchpad open")
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            v.place(down: true)
        }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction]) {
            self.rowsStack.alpha = 0
        }
    }

    private func hideTouchpad(animated: Bool) {
        guard touchpadShown, let v = touchpad else { return }
        touchpadShown = false
        v.showFinger(at: nil)
        guard animated else {
            rowsStack.layer.removeAllAnimations()
            v.place(down: false); v.isHidden = true
            rowsStack.alpha = 1
            return
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
            v.place(down: false)
        } completion: { _ in if !self.touchpadShown { v.isHidden = true } }
        UIView.animate(withDuration: 0.16, delay: 0.06, options: [.allowUserInteraction]) {
            self.rowsStack.alpha = 1
        }
    }

    /// Puts away what a hold slid in, before the keyboard is used again.
    public func closeSlideIns() {
        hideClipboard(animated: false)
        hideEmojiDrawer(animated: false)
        hideTouchpad(animated: false)
    }

    private func startTrackpad(_ t: UITouch) {
        let p = t.location(in: self)
        trackpad = (t, p.x, p.y)
        trackpadMoved = false
        // read the text now, before any move makes the app's copy stale
        let before = Array(target?.contextBefore ?? "")
        trackText = (before + Array(target?.contextAfter ?? ""), before.count, nil)
        touchpad?.showFinger(at: convert(p, to: touchpad))
        log("trackpad start")
    }

    private func trackCursor(_ t: UITouch) {
        guard var tp = trackpad else { return }
        let p = t.location(in: self)
        touchpad?.showFinger(at: convert(p, to: touchpad))
        let steps = Int((p.x - tp.anchorX) / Self.trackpadStep)
        if steps != 0 {
            trackpadMoved = true
            target?.moveCursor(by: steps)
            tp.anchorX += CGFloat(steps) * Self.trackpadStep
            if var tt = trackText {
                tt.pos += steps; tt.column = nil
                trackText = tt.text.indices.contains(tt.pos) || tt.pos == tt.text.count ? tt : nil
            }
        }
        let lines = Int((p.y - tp.anchorY) / Self.trackpadLineStep)
        if lines != 0 {
            trackpadMoved = true
            tp.anchorY += CGFloat(lines) * Self.trackpadLineStep
            for _ in 0..<abs(lines) { moveLine(lines < 0 ? -1 : 1) }
        }
        trackpad = tp
    }

    /// Characters per line the trackpad assumes when it wraps a long
    /// paragraph: about what fits across a full-width text field at the
    /// standard text size (the app's real layout is not visible to a
    /// keyboard).
    private var trackpadLineWidth: Int { max(20, Int((bounds.width - 40) / 9.5)) }

    /// Moves the cursor one line up (−1) or down (+1), to the same column.
    private func moveLine(_ delta: Int) {
        guard let target else { return }
        func read() -> (text: [Character], pos: Int, column: Int?) {
            let before = Array(target.contextBefore)
            return (before + Array(target.contextAfter), before.count, nil)
        }
        var tt = trackText ?? read()
        let w = trackpadLineWidth
        let ls = CursorLines.lines(tt.text, width: w)
        let column = tt.column ?? (tt.pos - ls[CursorLines.lineIndex(of: tt.pos, in: ls)].start)
        var to = CursorLines.move(tt.text, from: tt.pos, by: delta, column: column, width: w)
        if to == nil, trackText != nil {
            // past the edge of the text read so far: the app shares more
            // around the cursor's new place, so read again
            tt = read()
            to = CursorLines.move(tt.text, from: tt.pos, by: delta, column: column, width: w)
        }
        guard let to, to != tt.pos else { trackText = tt; return }
        target.moveCursor(by: to - tt.pos)
        tt.pos = to; tt.column = column
        trackText = tt
        if hapticsEnabled { haptics.impactOccurred(intensity: 0.5); haptics.prepare() }
    }

    private func endTrackpad() {
        let touch = trackpad?.touch
        trackpad = nil
        trackText = nil
        touchpad?.showFinger(at: nil)
        // The hold that opened it and moved the cursor in one go is done.
        if trackpadMoved, held.contains(where: { $0.touch === touch }) { hideTouchpad(animated: true) }
        swipedWord = nil
        log("trackpad end")
        // The cursor is somewhere new: suggest for the word it is in now.
        refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
    }

    // MARK: - swipe typing

    /// Letters a swipe can start on and pass through: the plain a–z keys.
    private static func isSwipeLetter(_ key: Key) -> Bool {
        guard case .character(let c) = key.action, c.count == 1, let ch = c.first else { return false }
        return ch.isASCII && ch.isLetter
    }

    /// A touch becomes a swipe once it is this far from where it went down —
    /// further than a tap drifts or a slide to the neighbouring key (to fix
    /// a mistap) goes.
    private var swipeThreshold: CGFloat {
        (allKeyButtons.first { Self.isSwipeLetter($0.key) }?.bounds.width ?? 40) * 1.2
    }

    private func trackSwipe(_ t: UITouch, _ event: UIEvent?) {
        guard var s = swipe else { return }
        let pts = (event?.coalescedTouches(for: t) ?? [t]).map { $0.location(in: self) }
        s.points.append(contentsOf: pts)
        if !s.active {
            guard let i = held.firstIndex(where: { $0.touch === t }), held[i].key.alternate == nil else {
                swipe = nil                          // the long-press popup is open: not a swipe
                return
            }
            let a = s.points[0], b = s.points[s.points.count - 1]
            if hypot(b.x - a.x, b.y - a.y) >= swipeThreshold {
                s.active = true
                let k = held[i].key
                k.committed = true                   // the swipe types, not the key it began on
                k.longPress?.invalidate(); k.longPress = nil
                k.button.isHighlighted = false
                hidePreview(animated: false)
                log("swipe start")
            }
        }
        swipe = s
        if s.active { drawTrail(s.points) }
    }

    /// The letter keys' centres and the key pitch, for the decoder, which
    /// works in key units (see `SwipePoint`).
    private func swipeGeometry() -> (keys: SwipeKeys, unit: CGSize)? {
        let letters = allKeyButtons.filter { Self.isSwipeLetter($0.key) }
        guard let unit = letters.first?.bounds.size, unit.width > 0, unit.height > 0 else { return nil }
        var centers: [Character: SwipePoint] = [:]
        for b in letters {
            guard case .character(let c) = b.key.action, let ch = c.lowercased().first else { continue }
            let f = b.convert(b.bounds, to: self)
            centers[ch] = SwipePoint(Double(f.midX / unit.width), Double(f.midY / unit.height))
        }
        return (SwipeKeys(centers: centers), unit)
    }

    private func endSwipe(_ points: [CGPoint]) {
        fadeTrail()
        guard let predictor, let geo = swipeGeometry() else { return }
        let path = points.map { SwipePoint(Double($0.x / geo.unit.width), Double($0.y / geo.unit.height)) }
        let keys = geo.keys
        let started = CACurrentMediaTime()
        swipeTask = Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .userInitiated) {
                predictor.decodeSwipe(path, keys: keys, limit: 3)
            }.value
            guard let self else { return }
            // Counts and timing only — never the word.
            self.log(String(format: "swipe: %d points, %d words, %.0f ms",
                            path.count, found.count, (CACurrentMediaTime() - started) * 1000))
            self.insertSwiped(found.map(\.word))
        }
    }

    /// Types the swiped word and offers the other readings in the strip,
    /// where picking one replaces it.
    private func insertSwiped(_ words: [String]) {
        guard !words.isEmpty, let target else { return }
        let ctx = target.contextBefore
        // As on the system keyboard: a swiped word after a word or
        // punctuation gets its space first.
        let needsSpace = ctx.last.map { !$0.isWhitespace && !"([{\"'“‘«/-".contains($0) } ?? false
        let spaced = needsSpace ? ctx + " " : ctx
        let capital = isShifted || startsCapital(after: spaced)
        let shown = words.map { w -> String in
            if capsLock { return w.uppercased() }
            return capital ? w.prefix(1).uppercased() + w.dropFirst() : w
        }
        if needsSpace { target.insert(" ") }
        target.insert(shown[0])
        swipedWord = shown[0]
        lastKeyWasSpace = false
        if isShifted && !capsLock { isShifted = false; refreshShiftState() }
        refresh(context: target.contextBefore, applyAutoCap: false)
        suggestionBar.show(shown.map { Suggestion(swiped: $0) })
    }

    private func drawTrail(_ pts: [CGPoint]) {
        guard let first = pts.first else { return }
        let l = trail ?? {
            let l = CAShapeLayer()
            l.fillColor = nil
            l.lineWidth = 6
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
            trail = l
            return l
        }()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.removeAllAnimations()
        l.opacity = 1
        l.strokeColor = UIColor.systemBlue.withAlphaComponent(0.5).resolvedColor(with: traitCollection).cgColor
        let path = UIBezierPath()
        path.move(to: first)
        for q in pts.dropFirst() { path.addLine(to: q) }
        l.path = path.cgPath
        CATransaction.commit()
    }

    private func fadeTrail() {
        guard let l = trail else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.25
        l.opacity = 0
        l.add(fade, forKey: "fade")
    }

    // MARK: - long press: alternate letters

    private var alternatesPopup: UIView?
    private var alternateCells: [UILabel] = []

    private func armLongPress(_ k: HeldKey) {
        if k.button.key.action == .space { return armTrackpad(k) }
        if k.button.key.action == .clipboard { return armClipboard(k) }
        if k.button.key.action == .plane(.emoji) { return armEmoji(k) }
        if k.button.key.action == .plane(.numbers), plane == .letters, !numpadShown { return armNumpad(k) }
        if plane == .numberPad, case .character(let c) = k.button.key.action,
           c == numberPadDecimal || c == "0" { return armNumberOrder(k) }
        if numpadShown, let pad = numpad, k.button.isDescendant(of: pad),
           case .character(let c) = k.button.key.action, c == "," || c == "0" { return armNumberOrder(k) }
        guard !k.button.key.alternates.isEmpty else { return }
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed else { return }
                self.showAlternates(for: k)
            }
        }
    }

    private func showAlternates(for k: HeldKey) {
        hidePreview(animated: false)
        hideAlternates()
        let b = k.button
        let upper = shiftAppliesToKeys
        let keyFrame = b.convert(b.bounds, to: self).insetBy(dx: b.faceInset.width, dy: b.faceInset.height)
        let cellW = max(keyFrame.width + 8, 40), h = min(54, keyFrame.minY + 4)
        let w = cellW * CGFloat(b.key.alternates.count) + 8
        let x = min(max(keyFrame.minX - 4, 2), bounds.width - w - 2)

        let popup: UIView, content: UIView
        if usesGlass, #available(iOS 26.0, *) {
            let v = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            v.cornerConfiguration = .corners(radius: .fixed(14))
            popup = v; content = v.contentView
        } else {
            let v = UIView()
            v.backgroundColor = KeyboardColors.popup
            v.layer.cornerRadius = 10
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.3
            v.layer.shadowRadius = 4
            v.layer.shadowOffset = CGSize(width: 0, height: 2)
            popup = v; content = v
        }
        popup.isUserInteractionEnabled = false
        popup.frame = CGRect(x: x, y: max(keyFrame.minY - h + 4, 0), width: w, height: h)
        alternateCells = b.key.alternates.enumerated().map { i, s in
            let l = UILabel(frame: CGRect(x: 4 + CGFloat(i) * cellW, y: 4, width: cellW, height: h - 8))
            l.text = upper && s != "ß" ? s.uppercased() : s   // ß has no one-letter capital
            l.font = .systemFont(ofSize: 28, weight: .regular)
            l.textAlignment = .center
            l.layer.cornerRadius = 8
            l.layer.cornerCurve = .continuous
            l.clipsToBounds = true
            content.addSubview(l)
            return l
        }
        addSubview(popup)
        alternatesPopup = popup
        k.alternate = 0
        highlightAlternate(0)
        if hapticsEnabled { haptics.impactOccurred(); haptics.prepare() }
    }

    /// Follow the finger across the popup; far below it, nothing is selected.
    private func trackAlternates(_ k: HeldKey, at p: CGPoint) {
        guard let popup = alternatesPopup, !alternateCells.isEmpty else { return }
        let q = convert(p, to: popup)
        var i = -1
        if q.y < popup.bounds.maxY + 50 {
            let cellW = alternateCells[0].bounds.width
            i = min(max(Int((q.x - 4) / cellW), 0), alternateCells.count - 1)
        }
        if i != k.alternate { k.alternate = i; highlightAlternate(i) }
    }

    private func highlightAlternate(_ i: Int) {
        for (j, l) in alternateCells.enumerated() {
            l.backgroundColor = j == i ? .systemBlue : .clear
            l.textColor = j == i ? .white : .label
        }
    }

    private func hideAlternates() {
        alternatesPopup?.removeFromSuperview()
        alternatesPopup = nil
        alternateCells = []
    }

    /// Keys that are committed early when another key goes down. Modifiers and
    /// backspace are excluded: their meaning depends on being held or released.
    private static func rollsOver(_ key: Key) -> Bool {
        switch key.action {
        case .character, .space: return true
        default: return false
        }
    }

    private func press(_ b: KeyButton) {
        spaceKey?.endHint()                  // typing starts: the caption gives way
        let swiped = swipedWord
        swipedWord = nil
        let picked = justPicked
        justPicked = nil
        // A suggestion picked and deleted straight away was the wrong one.
        if b.key.action == .backspace, let w = picked, let ctx = target?.contextBefore,
           ctx.hasSuffix(w + " ") || ctx.hasSuffix(w) {
            activeLexicon?.undoPick(w)
            log("suggestion undone")
        }
        if hapticsEnabled {
            haptics.impactOccurred()
            haptics.prepare()                 // keep the engine warm for the next key
        }
        b.isHighlighted = true
        showPreview(for: b)
        if b.key.action == .backspace {
            let before = lastContext ?? target?.contextBefore ?? ""
            if let w = swiped, let ctx = target?.contextBefore, ctx.hasSuffix(w) {
                for _ in 0..<w.count { target?.deleteBackward() }
                refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
            } else {
                deleteBackward()
            }
            // Hold to repeat, as the system keyboard does.
            backspaceTimer?.invalidate()
            backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                self?.beginDeleteSlide(textAtPress: before)
                self?.backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
                    self?.repeatDelete()
                }
            }
        }
        switch b.key.action {
        case .backspace: clickSound.play(.delete)
        case .space, .return: clickSound.play(.space)
        case .character: clickSound.play(.key)
        default: clickSound.play(.space)             // shift, 123, emoji, globe: the modifier sound
        }
    }

    /// When the last key went down, to tell fast typing from a deliberate
    /// suggestion tap.
    private var lastKeyDown: CFTimeInterval = 0

    /// Whether the last key committed was the space bar (for double-space).
    private var lastKeyWasSpace = false

    private func commit(_ b: KeyButton) {
        defer { lastKeyWasSpace = b.key.action == .space }
        switch b.key.action {
        case .character(let c):
            if let up = b.key.shifted {
                // a two-character key: never uppercased ("kr" stays "kr")
                insertCharacter(isShifted && shiftByUser && !capsLock ? up : c, keepCase: true)
            } else {
                insertCharacter(c)
            }
            return
        case .tab:
            learnFinishedWord()
            target?.insert("\t")
        case .capsLock:
            capsLock.toggle()
            isShifted = capsLock
            shiftByUser = false
            shiftTapped = CACurrentMediaTime()
            refreshShiftState()
            return
        case .backspace:
            return                                   // handled on press
        case .shift:
            if isShifted && !capsLock { capsLock = true }
            else if capsLock { capsLock = false; isShifted = false }
            else { isShifted = true }
            shiftByUser = isShifted && !capsLock
            shiftTapped = CACurrentMediaTime()
            refreshShiftState()
            // Return early: auto-capitalisation must not run here, or it would
            // immediately undo the shift the user just pressed.
            return
        case .space:
            learnFinishedWord()
            // Double space types ". ", as on the system keyboard — the only
            // quick full stop now that the letters plane has no "." key.
            // Only when the previous key really was the space bar: the host's
            // text can lag a fast typist, and "t␣" read as "␣␣" would delete
            // the t to make ". ".
            let ctx = lastContext ?? ""
            if lastKeyWasSpace, ctx.hasSuffix(" "), let c = ctx.dropLast().last, c.isLetter || c.isNumber {
                target?.deleteBackward()
                target?.insert(". ")
            } else {
                target?.insert(" ")
            }
        case .return:
            learnFinishedWord()
            target?.insert("\n")
        case .nextKeyboard: target?.switchKeyboard?(); return
        case .closeNumpad: hideNumpad(animated: true); return
        case .clipboard: copyOrPaste(b); return
        case .dismissKeyboard: target?.dismissKeyboard?(); return
        case .plane(let p):
            plane = p
            rebuildKeys()
            return                                   // likewise: not a text edit
        case .gap:
            return                                   // not a key; never pressed
        }
        refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
    }

    /// Types a letter, applying and then releasing a one-shot shift.
    private func insertCharacter(_ c: String, keepCase: Bool = false) {
        lastKeyWasSpace = false
        // Punctuation ends a word too ("illoqarfik," / "illoqarfik?").
        if let ch = c.first, !Self.isWordChar(ch) { learnFinishedWord() }
        target?.insert((isShifted || capsLock) && !keepCase ? c.uppercased() : c)
        if isShifted && !capsLock { isShifted = false; refreshShiftState() }
        refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
    }

    private func deleteBackward() {
        target?.deleteBackward()
        refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
    }

    /// Capitalise at the start of text and after sentence-ending punctuation,
    /// matching system behaviour.
    static func shouldCapitalise(after before: String) -> Bool {
        before.isEmpty || before.hasSuffix(". ") || before.hasSuffix("? ")
            || before.hasSuffix("! ") || before.hasSuffix("\n")
    }

    /// The same in this field, which may want no capitals.
    private func startsCapital(after before: String) -> Bool {
        target?.wantsCapitals != false && Self.shouldCapitalise(after: before)
    }

    private func autoCapitalise(for ctx: String) {
        guard !capsLock else { return }
        let should = startsCapital(after: ctx)
        if should != isShifted { isShifted = should; shiftByUser = false; refreshShiftState() }
    }

    /// Shift for a text our own keys did not leave: there already when the
    /// keyboard opened, emptied by the app after sending, or with the cursor
    /// in another place. An app may report our own keys late, each with the
    /// text as it was then, so this waits for a pause in the typing; and a
    /// shift just tapped stays.
    private func followText(_ ctx: String) {
        shiftTimer?.invalidate()
        let now = CACurrentMediaTime(), wait = lastEdit + 0.3 - now
        guard now - shiftTapped > 1 else { return }
        guard wait > 0 else { return autoCapitalise(for: ctx) }
        shiftTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.followText(self.target?.contextBefore ?? "")
            }
        }
    }

    // MARK: - prediction

    private static func isWordChar(_ ch: Character) -> Bool {
        ch.isLetter || ch == "-" || ch == "'"
    }

    /// The word being typed: the trailing run of letters before the cursor.
    static func currentWord(in ctx: String) -> String {
        String(ctx.reversed().prefix(while: isWordChar).reversed())
    }

    /// The word just finished: the letter run before trailing spaces. Empty
    /// unless the cursor sits directly after "word ".
    /// The words of the current sentence (after the last . ! ? or line
    /// break), lowercase letters only — the neural model's context.
    static func sentenceSoFar(_ ctx: String) -> [String] {
        let tail = ctx.split(omittingEmptySubsequences: false, whereSeparator: { ".!?\n".contains($0) }).last ?? ""
        return Array(NeuralLM.words(String(tail)).suffix(20))
    }

    static func previousWord(in ctx: String) -> String {
        var rest = Substring(ctx)
        guard rest.last == " " else { return "" }
        while rest.last == " " { rest.removeLast() }
        return String(rest.reversed().prefix(while: isWordChar).reversed())
    }

    /// Called by the host on `textDidChange` (and by the preview). Skips the
    /// work when the text is what the last keystroke already handled.
    public func updateSuggestions() {
        let ctx = target?.contextBefore ?? ""
        if ctx != lastContext { followText(ctx) }
        suggest(for: ctx)
    }

    /// The host moved to another field (or the keyboard reappeared): its
    /// text may read the same as the last one's — empty, say — but what the
    /// strip offers can differ (a login field), so refresh regardless.
    public func fieldChanged() {
        lastContext = nil
        applyFieldInput()
        updateSuggestions()
    }

    /// The decimal separator of the number pad, or nil for whole numbers.
    private var numberPadDecimal: String?
    /// The number pads with 7 8 9 on top — the slide-in one and the one
    /// for number fields — switched by holding "," (or 0). Calculator order
    /// by default, as many here are used to it. Kept in the keyboard's own
    /// storage: it is the keyboard's choice.
    private var calculatorOrder =
        UserDefaults.standard.object(forKey: "allaat.numberPadCalculatorOrder") as? Bool ?? true

    /// Holding "," (or 0, on whole-number pads that have no ",") switches
    /// the number pad between phone order (1 2 3 on top) and calculator
    /// order (7 8 9 on top); the choice is remembered.
    private func armNumberOrder(_ k: HeldKey) {
        k.longPress = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self, weak k] _ in
            MainActor.assumeIsolated {
                guard let self, let k, !k.committed else { return }
                k.committed = true                   // the hold switches the order: no character
                k.button.isHighlighted = false
                self.hidePreview(animated: false)
                self.calculatorOrder.toggle()
                UserDefaults.standard.set(self.calculatorOrder, forKey: "allaat.numberPadCalculatorOrder")
                if self.hapticsEnabled { self.haptics.impactOccurred(); self.haptics.prepare() }
                self.log("number pad order: " + (self.calculatorOrder ? "calculator" : "phone"))
                if self.plane == .numberPad { self.rebuildKeys() } else { self.rebuildNumpad() }
            }
        }
    }
    /// The plane the field chose (not the user), to undo on leaving it.
    private var fieldChosePlane = false

    /// A field that asks for numbers opens on numbers, as the system
    /// keyboard does: the number pad for amounts and codes (with the
    /// phone's own decimal separator — a comma in Greenland and Denmark —
    /// for decimals), the number plane for numbers and punctuation. Leaving
    /// such a field goes back to letters. Phone-number fields never get here:
    /// iOS shows its own keyboard there.
    private func applyFieldInput() {
        let input = target?.fieldInput ?? .text
        var want: KeyPlane? = nil
        switch input {
        case .integer: want = .numberPad; numberPadDecimal = nil
        case .decimal: want = .numberPad; numberPadDecimal = Locale.current.decimalSeparator ?? ","
        case .numbers: want = .numbers
        case .text: break
        }
        if let w = want {
            if plane != w || w == .numberPad { plane = w; rebuildKeys() }
            fieldChosePlane = true
        } else if fieldChosePlane {
            fieldChosePlane = false
            plane = .letters
            rebuildKeys()
        }
    }

    /// After a change of our own.
    private func refresh(context ctx: String, applyAutoCap: Bool) {
        lastEdit = CACurrentMediaTime()
        if applyAutoCap { autoCapitalise(for: ctx) }
        suggest(for: ctx)
    }

    private func suggest(for ctx: String) {
        guard ctx != lastContext else { return }
        lastContext = ctx
        correctionTask?.cancel()
        if suggestionTouch != nil { barUpdatePending = true; return }
        guard let predictor else { return suggestionBar.show([]) }
        // Queries cost ~0.2 ms, so running synchronously per keystroke is fine.
        let w = Self.currentWord(in: ctx)
        if !w.isEmpty {
            let start = Self.shouldCapitalise(after: String(ctx.dropLast(w.count)))
            var s = forgiveSlips
                ? predictor.completeForgiving(w, limit: 5, personal: activeLexicon)
                : predictor.complete(w, limit: 5, personal: activeLexicon)
            s = Array((activeLexicon?.demoteUndone(s) ?? s).prefix(3))
            if placeNamesEnabled {
                // At a sentence start the capital is the keyboard's own, and
                // nearly any capitalised start matches some street: there a
                // street took the last slot from real words ("Qujan" →
                // Qujanarteq for Qujanarsuaq). So streets wait for a capital
                // the user typed — or an address field. Towns, and a street's
                // next word ("Prs. ⎵" → Benediktesvej), are offered as before.
                let streets = !start || target?.isAddressField == true
                s = PlaceNames.boost(s, prefix: w, before: String(ctx.dropLast(w.count)), limit: 3,
                                     streets: streets)
            }
            // No real word starts like this: offer the closest real words —
            // once typing pauses, and off the main thread (see below).
            if s.isEmpty, predictor.learnableForm(w, sentenceStart: start) == nil,
               !userKnows(w, sentenceStart: start), !EmojiHints.isListedWord(w) {
                showCorrectionsLater(for: w, sentenceStart: start, replacingPrevious: false, context: ctx)
            }
            // Once the word is complete, its emoji takes the last slot.
            if let e = EmojiHints.emoji(for: w),
               predictor.learnableForm(w, sentenceStart: true) != nil || EmojiHints.isListedWord(w) {
                s = Array(s.prefix(2)) + [Suggestion(emoji: e)]
            }
            return suggestionBar.show(s)
        }
        // Nothing typed in a login field: the way to Password AutoFill, as the
        // system keyboard offers it there.
        if target?.isLoginField == true { return suggestionBar.show([.passwords]) }
        // Nothing typed yet: after a finished word, offer a spelling fix if it
        // is not a real word; otherwise its emoji and likely successors.
        let prev = Self.previousWord(in: ctx)
        let street = placeNamesEnabled ? PlaceNames.continuation(of: ctx, prefix: "") : nil
        // ("Prs. ⎵" ends in a full stop, so it has no word before the space.)
        guard !prev.isEmpty else { return suggestionBar.show(street.map { [Suggestion(name: $0)] } ?? []) }
        let trailing = ctx.reversed().prefix { $0 == " " }.count
        let prevStart = Self.shouldCapitalise(after: String(ctx.dropLast(trailing + prev.count)))
        if predictor.learnableForm(prev, sentenceStart: prevStart) == nil,
           !userKnows(prev, sentenceStart: prevStart), !EmojiHints.isListedWord(prev),
           !(placeNamesEnabled && PlaceNames.isStreetWord(prev)) {
            showCorrectionsLater(for: prev, sentenceStart: prevStart, replacingPrevious: true, context: ctx)
        }
        var s = predictor.nextWords(after: prev, limit: 5, sentence: Self.sentenceSoFar(ctx))
        s = Array((activeLexicon?.demoteUndone(s) ?? s).prefix(3))
        // A street's next word ("Imiilersuup ⎵" → "Aqqutaa"), in the middle.
        if let street, !s.contains(where: { $0.word == street }) {
            s.insert(Suggestion(name: street), at: min(1, s.count))
            s = Array(s.prefix(3))
        }
        if let e = EmojiHints.emoji(for: prev) { s = [Suggestion(emoji: e)] + s.prefix(2) }
        suggestionBar.show(s)
    }

    private func accept(_ s: Suggestion) {
        if s.opensPasswords {
            log("passwords → next keyboard")
            target?.switchKeyboard?()
            return
        }
        // Read the host's text now rather than trusting the last refresh: the
        // word is about to be deleted, so its length must be current.
        lastKeyWasSpace = false
        swipedWord = nil
        let ctx = target?.contextBefore ?? lastContext ?? ""
        let w = Self.currentWord(in: ctx)
        if s.replacesPrevious {
            // "angisuuvok ⎵" → "angisuuvoq ⎵": swap the finished word, keep the spaces.
            let spaces = ctx.reversed().prefix { $0 == " " }.count
            let prev = Self.previousWord(in: ctx)
            for _ in 0..<(spaces + prev.count) { target?.deleteBackward() }
            target?.insert(s.word + String(repeating: " ", count: max(spaces, 1)))
            let before = String(ctx.dropLast(spaces + prev.count))
            // The replaced word was a typo: don't keep learning it.
            if let form = predictor?.unknownForm(prev, sentenceStart: Self.shouldCapitalise(after: before)) {
                activeLexicon?.rejected(form)
            }
            learn(s.word, before: before, weight: 2)
            refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
            justPicked = s.word
            return
        }
        if s.isEmoji {
            // Keep the word; the emoji goes after it ("nuannaarpunga 😊 ").
            if !w.isEmpty { learnFinishedWord(); target?.insert(" ") }
            target?.insert(s.word + " ")
            refresh(context: target?.contextBefore ?? "", applyAutoCap: true)
            return
        }
        learn(s.word, before: String(ctx.dropLast(w.count)), weight: 2)
        for _ in 0..<w.count { target?.deleteBackward() }
        target?.insert(s.word + " ")
        isShifted = false
        refreshShiftState()
        refresh(context: target?.contextBefore ?? "", applyAutoCap: false)
        justPicked = s.word
    }
}

/// Opts the keyboard in to system key-click sounds. `playInputClick()` only
/// sounds when an on-screen input view says it enables clicks, and only if
/// the user has Keyboard Feedback → Sound on and the ringer is not silenced.
extension KeyboardPanel: UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
/// The keyboard's background colour (per theme), fading in over the top
/// `fade` points. A gradient layer — no blur, no offscreen pass.
private final class FadedBackground: UIView {
    static let fade: CGFloat = 24
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }
    private let color: UIColor, bottom: UIColor

    /// `bottom`: the colour it shades into, if not the same all over.
    init(color: UIColor, bottom: UIColor? = nil) {
        self.color = color
        self.bottom = bottom ?? color
        super.init(frame: .zero)
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: FadedBackground, _: UITraitCollection) in
            self.applyColors()
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func applyColors() {
        let c = color.resolvedColor(with: traitCollection)
        gradient.colors = [c.withAlphaComponent(0).cgColor, c.cgColor,
                           bottom.resolvedColor(with: traitCollection).cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = max(bounds.height, 1)
        gradient.locations = [0, NSNumber(value: Double(min(Self.fade / h, 1))), 1]
    }
}
/// Erfalasorput, Greenland's flag, behind the whole keyboard: white over
/// red, and a circle red over white. Drawn, not an image, so it is sharp at
/// any size and costs no memory. The flag's own geometry, fitted to the
/// keyboard: the circle is two thirds of the height across, its centre 7/18
/// of the width from the left.
final class FlagBackground: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ rect: CGRect) {
        let w = bounds.width, h = bounds.height, mid = h / 2
        let red = KeyboardColors.flagRed
        UIColor.white.setFill(); UIRectFill(bounds)
        red.setFill(); UIRectFill(CGRect(x: 0, y: mid, width: w, height: h - mid))
        let c = CGPoint(x: w * 7 / 18, y: mid), r = h / 3
        let top = UIBezierPath(arcCenter: c, radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
        top.close(); red.setFill(); top.fill()
        let bottom = UIBezierPath(arcCenter: c, radius: r, startAngle: 0, endAngle: .pi, clockwise: true)
        bottom.close(); UIColor.white.setFill(); bottom.fill()
    }
}
#endif
