import UIKit
import KalaallisutEngine
import KeyboardUI
import Entitlement

/// Kalaallisut keyboard.
///
/// Two things ship together here on purpose, and neither compromises the
/// other. Full prediction runs entirely on-device — there is no network code,
/// so nothing typed is ever sent anywhere. The extension does request Full
/// Access, but only because iOS withholds haptics, key sounds and the
/// clipboard from keyboards without it; everything else works identically
/// when it is off. And the keyboard itself needs a subscription: this
/// controller checks what the container app wrote into a shared App Group
/// after a StoreKit purchase, and shows the real keyboard only while that is
/// valid. The check is local and instant; no network call, no
/// StoreKit code, and no Full Access needed for it.
final class KeyboardViewController: UIInputViewController {
    private var panel: KeyboardPanel?
    private var lockedView: LockedKeyboardView?
    /// The keyboard's height: taller on a full-width iPad, and taller again
    /// in landscape there (see KeyboardPanel.preferredHeight).
    private var heightConstraint: NSLayoutConstraint?
    private var proxyTarget: ProxyTarget?
    /// The word data, loaded once and shared by all controllers: iOS makes a
    /// new one each time the keyboard opens.
    private static var predictor: Predictor?
    /// The AI ranking switch as it was when the predictor was loaded.
    private static var loadedAIRanking: Bool?
    /// The AI ranking switch as it was when this panel was built.
    private var panelAIRanking: Bool?
    /// Words this user types, in the extension's own storage (no Full Access
    /// needed, never shared or sent). See PersonalLexicon.
    private lazy var lexicon = PersonalLexicon()
    /// Texts used with the clipboard key, in the extension's own storage.
    private lazy var clipboard = ClipboardHistory(url: ClipboardHistory.defaultURL())
    private static let appliedResetKey = "kukkuniiaat.learning.appliedReset"

    /// The room iOS has put above the keyboard. First as it was last time:
    /// iOS may use our height at once, so it has to be a good guess. Then
    /// worked out from how the keyboard came up and the height iOS started
    /// the view at. It is this controller's own, since the one before may
    /// still be on its way out.
    private var room = lastRoom
    private static var lastRoom = RoomAbove.none
    private var start: RoomAbove.Start?
    private var startHeight: CGFloat?

    /// How did the keyboard come up? Shared by all controllers: iOS makes a
    /// new one each time, in the same process.
    private static weak var current: KeyboardViewController?
    private static let leftFieldKey = "allaat.leftField"
    private static var tracker = ArrivalTracker(
        leftForAnother: UserDefaults.standard.string(forKey: leftFieldKey).flatMap(UUID.init)) {
        didSet {
            guard tracker.leftForAnother != oldValue.leftForAnother else { return }
            UserDefaults.standard.set(tracker.leftForAnother?.uuidString, forKey: leftFieldKey)
        }
    }
    /// Goes on while the phone sleeps.
    private static var now: TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
    /// Once for the whole process: the messages may come after the controller is gone.
    private static let watchApp: Void = {
        func when(_ name: Notification.Name, _ act: @escaping @MainActor @Sendable () -> Void) {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated(act)
            }
        }
        when(.NSExtensionHostWillResignActive) {
            tracker.appResigned()
            notes.note("resign", at: now)
        }
        when(.NSExtensionHostDidBecomeActive) {
            notes.note("active", at: now)
            if tracker.appActivated(at: now) { startPulse() }
            current?.updateRoom()
            if notes.isWritten { current?.writeNotes() }
        }
        when(.NSExtensionHostDidEnterBackground) {
            tracker.appLeft(at: now)
            notes.note("background", at: now)
        }
    }()
    /// For ten seconds after the keyboard has gone; iOS pauses this process
    /// sooner. See ArrivalTracker.
    private static var pulse: Timer?
    private static func startPulse() {
        let end = now + 10
        pulse?.invalidate()
        pulse = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                tracker.alive(at: now)
                if now > end { pulse?.invalidate() }
            }
        }
    }

    /// For the testers' height check in the app. Written down about a second
    /// after the keyboard has come up, and only in test versions.
    private static var notes = OpeningNotes()
    private func writeNotes() {
        guard Self.notes.isNew, KeyboardDiagnostics.enabled else { return }
        KeyboardDiagnostics.recordOpening(Self.notes.entry(sizes: String(
            format: "asked %.0f, got %.0f, start %.0f", heightConstraint?.constant ?? 0, view.bounds.height, startHeight ?? 0)))
    }

    /// The text field's id. Asked for this way because it is nil while there
    /// is no field, and `documentIdentifier` in Swift crashes on that.
    private var fieldID: UUID? {
        (textDocumentProxy as? NSObject)?.value(forKey: "documentIdentifier") as? UUID
    }

    private var field: ArrivalTracker.Field {
        let p = textDocumentProxy
        return .init(id: fieldID, text: p.documentContextBeforeInput,
                     traits: [p.keyboardType?.rawValue, p.returnKeyType?.rawValue, p.keyboardAppearance?.rawValue,
                              p.autocorrectionType?.rawValue, p.autocapitalizationType?.rawValue,
                              p.spellCheckingType?.rawValue, p.smartQuotesType?.rawValue, p.smartDashesType?.rawValue,
                              p.smartInsertDeleteType?.rawValue, p.enablesReturnKeyAutomatically.map { $0 ? 1 : 0 },
                              p.textContentType??.rawValue.hashValue],
                     remembered: p.documentInputMode?.primaryLanguage.map { $0 == Self.language ? .ours : .another })
    }

    /// Ours, as in Info.plist. Apple has a Greenlandic keyboard too.
    private static let language = "kl"

    /// iOS holds on to the outer view of a keyboard it has closed, with
    /// everything in it. Left there, a whole keyboard piled up for each
    /// opening until iOS ended the process for using too much memory.
    deinit {
        let left = [panel as UIView?, lockedView].compactMap { $0 }
        let remove: @MainActor @Sendable () -> Void = { left.forEach { $0.removeFromSuperview() } }
        if Thread.isMainThread { MainActor.assumeIsolated(remove) } else { DispatchQueue.main.async(execute: remove) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        _ = Self.watchApp
        Self.tracker.made(at: Self.now)
        Self.notes.note("made", at: Self.now)
        refreshForEntitlement()
    }

    /// iOS keeps a keyboard extension's process alive between uses, so
    /// `viewDidLoad` runs once and can be long stale: buy the unlock in the
    /// app, come back to a text field, and the old locked view would still be
    /// showing. Re-checking every time the keyboard appears fixes that, and it
    /// is cheap — one boolean read from the shared App Group.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Self.pulse?.invalidate()
        Self.current = self
        start = nil
        startHeight = nil
        let field = self.field, now = Self.now
        Self.notes.opened(Self.tracker.clues(for: field, at: now), at: now)
        Self.tracker.appeared(ObjectIdentifier(self), field: field, onlyEmojiElse: Self.onlyEmojiElse, at: now)
        findRoom()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, Self.current === self else { return }
            Self.tracker.settled()
            updateRoom()
            writeNotes()
        }
        // Settings are changed in the app while this process stays alive, so
        // re-read them on every appearance; the theme is baked into the key
        // views, so a change there means building a fresh panel.
        if let panel, panel.theme != Self.wantedTheme {
            panel.removeFromSuperview(); self.panel = nil
        }
        // the AI ranking switch (test) picks other ranking files: reload
        if let built = panelAIRanking, built != KeyboardSettings.aiRanking {
            panel?.removeFromSuperview(); panel = nil
        }
        refreshForEntitlement()
        // Without Full Access iOS discards haptics anyway; skip the work.
        panel?.hapticsEnabled = KeyboardSettings.hapticsEnabled && hasFullAccess
        panel?.swipeEnabled = KeyboardSettings.swipeTyping
        panel?.placeNamesEnabled = KeyboardSettings.placeNames
        panel?.forgiveSlips = KeyboardSettings.forgiveSlips
        panel?.numberRow = KeyboardSettings.numberRow
        panel?.clipboardAccess = hasFullAccess
        applyHeight()
        if KeyboardSettings.clipboardKeyEnabled {
            clipboard.keepFor = Double(KeyboardSettings.clipboardMinutes) * 60
            panel?.clipboard = clipboard      // also erases what has run out
        } else {
            if panel?.clipboard != nil || !clipboard.items().isEmpty { clipboard.clear() }
            panel?.clipboard = nil
        }
        panel?.closeSlideIns()                // start on the letters, not on old texts
        shownField = nil                      // possibly a different field than last time
        followField()
        // iOS plays a keyboard's sounds only with Full Access; without it,
        // the system click (unless clicks are off).
        KeyClick.canPlaySounds = hasFullAccess
        let click = KeyClick.from(KeyboardSettings.clickSound)
        panel?.clickSound = click == .off ? .off : (hasFullAccess ? click : .system)
        applyLearningSettings()
    }

    /// Learning switch and "Forget learned words" both come from the app. The
    /// reset is a token: erase once per token not yet acted on.
    private func applyLearningSettings() {
        if let token = KeyboardSettings.learningResetToken,
           token != UserDefaults.standard.string(forKey: Self.appliedResetKey) {
            lexicon.forgetAll()
            UserDefaults.standard.set(token, forKey: Self.appliedResetKey)
        }
        panel?.lexicon = lexicon
        panel?.learningEnabled = KeyboardSettings.learningEnabled
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let field = self.field
        Self.tracker.disappeared(ObjectIdentifier(self), field: field, at: Self.now)
        Self.notes.note(field.id == nil ? "down, no field" : "down", at: Self.now)
        if Self.current === self {
            writeNotes()
            Self.startPulse()
        }
        lexicon.save()
        if let panel, KeyboardDiagnostics.enabled, panel.keyTiming.keys > 0 || !panel.touchLog.isEmpty {
            let t = panel.keyTiming
            KeyboardDiagnostics.recordTiming(keys: t.keys, averageMs: t.keys > 0 ? t.totalMs / Double(t.keys) : 0, worstMs: t.worstMs)
            KeyboardDiagnostics.recordTouches(panel.touchLog, recognizers: recognizerNames)
            panel.resetKeyTiming()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        Self.tracker.wentAway(ObjectIdentifier(self), animated: animated)
        Self.notes.note(animated ? "out~" : "out", at: Self.now)
    }

    /// Typing felt instant inside the app's own preview but laggy in other
    /// apps, with the same code. The difference is the window: iOS attaches
    /// gesture recognizers to a third-party keyboard's window that hold back
    /// every touch-down until they have ruled out a system swipe. Letting
    /// touches through immediately removes that delay; the recognizers keep
    /// working, they just stop delaying delivery.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        relaxSystemGestures()
        // Reported back to the app so its settings screen can show whether
        // Full Access (needed for haptics) is actually on.
        KeyboardDiagnostics.record(fullAccess: hasFullAccess)
        recordFieldTraits()
        panel?.showSpaceCaption()
    }

    /// The field's settings (never its text), for the app's field check.
    /// Written only when they change: selectionDidChange fires on every
    /// keystroke, and each App Group write is a round trip to a system
    /// process — mid-typing lag.
    private var lastTraits: String?
    private func recordFieldTraits() {
        guard fieldID != nil, let t = proxyTarget else { return }
        let traits = t.fieldTraits
        guard traits != lastTraits else { return }
        lastTraits = traits
        if KeyboardDiagnostics.enabled { KeyboardDiagnostics.recordField(traits) }
        panel?.fieldChanged()                 // a login field shows "Passwords"
    }

    /// Every gesture recognizer between the keyboard and its window — not
    /// just the window's own — gets to watch touches but not hold them back.
    /// A recognizer that delays touch-began and then recognizes (a double
    /// tap, say) never delivers the touch at all: the second letter of "aa"
    /// or "ii" simply vanished. Also noted for the app's touch check.
    private var recognizerNames: [String] = []
    private func relaxSystemGestures() {
        var names: [String] = []
        var v: UIView? = view
        while let x = v {
            for gr in x.gestureRecognizers ?? [] {
                var name = "\(type(of: gr))"
                if let tap = gr as? UITapGestureRecognizer { name += " taps=\(tap.numberOfTapsRequired)" }
                if gr.delaysTouchesBegan { name += " (was delaying)" }
                names.append(name + " on \(type(of: x))")
                gr.delaysTouchesBegan = false
                gr.delaysTouchesEnded = false
            }
            v = x.superview
        }
        recognizerNames = names
    }

    private static var wantedTheme: KeyTheme {
        // the chosen theme, or the flag on 21 June (see activeTheme)
        KeyTheme(rawValue: KeyboardSettings.activeTheme()) ?? .glass
    }

    private func refreshForEntitlement() {
        // subscribed (the 7-day free trial included), or a tester
        if Entitlement.canType() {
            guard panel == nil else { return }
            lockedView?.removeFromSuperview(); lockedView = nil
            showKeyboard()
        } else {
            guard lockedView == nil else { return }
            panel?.removeFromSuperview(); panel = nil
            showLocked()
        }
    }

    private func showKeyboard() {
        let aiRanking = KeyboardSettings.aiRanking
        if Self.predictor == nil || Self.loadedAIRanking != aiRanking {
            Self.loadedAIRanking = aiRanking
            Self.predictor = Self.loadPredictor()
        }
        panelAIRanking = aiRanking
        let target = ProxyTarget(proxy: textDocumentProxy) { [weak self] in
            self?.advanceToNextInputMode()
        }
        target.dismissKeyboard = { [weak self] in self?.dismissKeyboard() }
        proxyTarget = target

        let panel = KeyboardPanel(predictor: Self.predictor, target: target,
                                  showsNextKeyboardKey: needsInputModeSwitchKey,
                                  theme: Self.wantedTheme)
        panel.clipboardTexts = ClipboardTexts(
            title: AppText.t("clipboard.title"), empty: AppText.t("clipboard.empty"),
            needsFullAccess: AppText.t("clipboard.fullaccess"),
            denied: AppText.t("clipboard.denied"), clear: AppText.t("clipboard.clear"))
        pin(panel)
        self.panel = panel
    }

    private func showLocked() {
        let locked = LockedKeyboardView(showsNextKeyboardKey: needsInputModeSwitchKey,
                                        message: AppText.t(Self.lockedMessageKey))
        locked.onNextKeyboard = { [weak self] in self?.advanceToNextInputMode() }
        pin(locked)
        self.lockedView = locked
    }

    /// Why the keyboard is locked: a paid month ran out, the free trial
    /// ended, or there was never a subscription.
    private static var lockedMessageKey: String {
        let until = Entitlement.subscribedUntil, trial = Entitlement.trialEnds
        if until != nil, until != trial { return "keyboard.locked.expired" }
        return trial != nil ? "keyboard.locked.trialEnded" : "keyboard.locked"
    }

    private func pin(_ v: UIView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: view.topAnchor),
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        heightConstraint?.isActive = false
        let h = v.heightAnchor.constraint(equalToConstant: preferredHeight)
        h.isActive = true
        heightConstraint = h
    }

    private var screenSize: CGSize { (view.window?.windowScene?.screen.bounds ?? view.bounds).size }

    private var preferredHeight: CGFloat {
        height(numberRow: KeyboardSettings.numberRow, room: room)
    }

    private func height(numberRow: Bool, room: RoomAbove) -> CGFloat {
        KeyboardPanel.preferredHeight(for: view.traitCollection, screen: screenSize,
                                      globe: needsInputModeSwitchKey, numberRow: numberRow, room: room)
    }

    /// Rotation, or the iPad keyboard floating / docking.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        noteStartHeight()
        applyHeight()
    }

    /// At first the view is as large as the screen, then as high as iOS
    /// starts it, and only then as high as we ask for. The one in the middle
    /// helps to tell whether there is room above the keyboard.
    private func noteStartHeight() {
        let screen = screenSize, h = view.bounds.height
        guard start == nil, view.window != nil, screen.height > screen.width,
              h > 0, h < screen.height / 2 else { return }
        start = .init(height: h, full: height(numberRow: false, room: .none),
                      withNumberRow: height(numberRow: true, room: .none))
        startHeight = h
        findRoom()
    }

    private func findRoom() {
        guard RoomAbove.isPossible() else { return }
        room = .find(Self.tracker.arrival, start: start, last: Self.lastRoom)
        if start != nil { Self.lastRoom = room }
        Self.notes.chose(room, Self.tracker.arrival, at: Self.now)
    }

    /// Is the emoji keyboard the only other one that is turned on?
    private static var onlyEmojiElse: Bool {
        var languages = UITextInputMode.activeInputModes.map(\.primaryLanguage)
        if let ours = languages.firstIndex(of: language) { languages.remove(at: ours) }
        return languages == ["emoji"]
    }

    /// Which field it is may have changed.
    private func typing() {
        let id = fieldID
        Self.tracker.typing(in: id)
        Self.notes.typing(in: id, at: Self.now)
    }

    /// By now it is clearer how the keyboard came up.
    private func updateRoom() {
        guard view.window != nil else { return }
        typing()
        findRoom()
        applyHeight()
    }

    private func applyHeight() {
        panel?.room = room
        let h = preferredHeight
        if let c = heightConstraint, c.constant != h { c.constant = h }
    }

    static func loadPredictor() -> Predictor? {
        guard let dfa = Bundle.main.url(forResource: "kal", withExtension: "dfa"),
              Bundle.main.url(forResource: "kal", withExtension: "frq") != nil else {
            NSLog("[Allaat] kal.dfa / kal.frq missing from the extension bundle")
            return nil
        }
        let files = KeyboardSettings.rankingFiles(beside: dfa)
        do {
            let p = try Predictor(dfaPath: dfa.path, freqPath: files.frq, bigramPath: files.bg)
            p.neural = KeyboardSettings.neuralModel(beside: dfa).flatMap { try? NeuralLM(path: $0) }
            return p
        }
        catch { NSLog("[Allaat] engine unavailable: %@", "\(error)"); return nil }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        typing()
        followField()
    }

    /// The field the keys are set for.
    private var shownField: UUID?

    /// Sets the keys for the text, and for the field if it is another one.
    /// Without a field they stay as they are: iOS has yet to hand it over
    /// (it can come after the keyboard), or the keyboard is closing.
    private func followField() {
        guard let id = fieldID else { return }
        if id == shownField { panel?.updateSuggestions(); return }
        shownField = id
        panel?.fieldChanged()
    }

    /// Fires when the host moves to another field (e.g. a new Safari tab)
    /// without the keyboard disappearing.
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        typing()
        recordFieldTraits()
    }
}
