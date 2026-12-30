import SwiftUI
import UIKit
import KalaallisutEngine
import KeyboardUI
import Entitlement

/// Hosts the real `KeyboardPanel` inside the container app.
///
/// Enabling a third-party keyboard takes a trip through Settings, which makes
/// the edit-run loop slow and hides the keyboard from anyone just trying the
/// app. This runs exactly the same code against a local text view.
struct KeyboardPreview: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PreviewController { PreviewController() }
    func updateUIViewController(_ vc: PreviewController, context: Context) {}
}

final class PreviewController: UIViewController, UITextViewDelegate {
    private let textView = UITextView()
    private var panel: KeyboardPanel?
    private var target: TextViewTarget?
    private var panelHeight: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        textView.font = .systemFont(ofSize: 19)
        textView.backgroundColor = .secondarySystemBackground
        textView.layer.cornerRadius = 10
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        textView.delegate = self
        // `-systemKeyboardPreview` leaves the system keyboard in place (and no
        // Allaat panel), to compare the two side by side when styling.
        let compareSystem = CommandLine.arguments.contains("-systemKeyboardPreview")
        if !compareSystem { textView.inputView = UIView() }   // suppress the system keyboard
        // …and, on iPad, its shortcut bar, which would cover the bottom row.
        textView.inputAssistantItem.leadingBarButtonGroups = []
        textView.inputAssistantItem.trailingBarButtonGroups = []
        // Without this iOS spell-checks Greenlandic against English and
        // underlines every word in red.
        textView.spellCheckingType = .no
        textView.autocorrectionType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        // `-keyboardType decimal|number|numbers` makes the preview field ask
        // for numbers, to see the number pad.
        if let i = CommandLine.arguments.firstIndex(of: "-keyboardType"), i + 1 < CommandLine.arguments.count {
            textView.keyboardType = ["decimal": .decimalPad, "number": .numberPad,
                                     "numbers": .numbersAndPunctuation][CommandLine.arguments[i + 1]] ?? .default
        }
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)

        let predictor = Self.loadPredictor()
        let t = TextViewTarget(textView: textView)
        target = t
        // `-theme ios|iosglass|glass|flat|keycaps|deepkeycaps|classic|glow|erfalasorput` overrides the setting, for comparing.
        var themeName = KeyboardSettings.activeTheme()
        if let i = CommandLine.arguments.firstIndex(of: "-theme"), i + 1 < CommandLine.arguments.count {
            themeName = CommandLine.arguments[i + 1]
        }
        let p = KeyboardPanel(predictor: predictor, target: t, theme: KeyTheme(rawValue: themeName) ?? .glass)
        p.placeNamesEnabled = KeyboardSettings.placeNames
        p.forgiveSlips = KeyboardSettings.forgiveSlips
        p.numberRow = KeyboardSettings.numberRow
        p.clickSound = KeyClick.from(KeyboardSettings.clickSound)
        // The preview's clipboard history is kept in memory only: the real
        // one is in the keyboard's storage.
        p.clipboardTexts = ClipboardTexts(
            title: AppText.t("clipboard.title"), empty: AppText.t("clipboard.empty"),
            needsFullAccess: AppText.t("clipboard.fullaccess"),
            denied: AppText.t("clipboard.denied"), clear: AppText.t("clipboard.clear"))
        if KeyboardSettings.clipboardKeyEnabled {
            let history = ClipboardHistory(url: nil)
            history.keepFor = Double(KeyboardSettings.clipboardMinutes) * 60
            // `-previewClipboard "a|b|c"` fills it, to see the clipboard history.
            if let i = CommandLine.arguments.firstIndex(of: "-previewClipboard"), i + 1 < CommandLine.arguments.count {
                for t in CommandLine.arguments[i + 1].split(separator: "|").reversed() { history.add(String(t)) }
            }
            p.clipboard = history
        }
        // The preview does not learn: its words would live in the app's
        // storage, not the keyboard's, and never reach the real keyboard.
        // `-previewLearning` gives it a throwaway store, for testing the
        // learning code without a device.
        if CommandLine.arguments.contains("-previewLearning") {
            let suite = UserDefaults(suiteName: "kukkuniiaat.previewLearning")!
            suite.removePersistentDomain(forName: "kukkuniiaat.previewLearning")
            p.lexicon = PersonalLexicon(defaults: suite)
        }
        p.translatesAutoresizingMaskIntoConstraints = false
        p.isHidden = compareSystem
        // The see-through theme shows the system's glass that iOS draws
        // behind a real keyboard; the preview has none, so a stand-in.
        if p.theme == .iosGlass {
            let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
            glass.translatesAutoresizingMaskIntoConstraints = false
            glass.isHidden = compareSystem
            view.addSubview(p)
            view.insertSubview(glass, belowSubview: p)
            NSLayoutConstraint.activate([
                glass.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                glass.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                glass.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                glass.topAnchor.constraint(equalTo: p.topAnchor),
            ])
        }
        if p.superview == nil { view.addSubview(p) }
        panel = p

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            textView.bottomAnchor.constraint(equalTo: p.topAnchor, constant: -12),

            p.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            p.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            p.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        let h = p.heightAnchor.constraint(equalToConstant: 260)
        h.isActive = true
        panelHeight = h
    }

    /// Same height as the real keyboard: taller on iPad, and in landscape there.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let h = KeyboardPanel.preferredHeight(for: KeyboardPanel.style(for: traitCollection),
                                              landscape: view.bounds.width > view.bounds.height,
                                              numberRow: KeyboardSettings.numberRow)
        if let c = panelHeight, c.constant != h { c.constant = h }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        panel?.fieldChanged()                 // a number field opens on numbers
        panel?.showSpaceCaption()
        textView.becomeFirstResponder()
        // `-prefill <text>` seeds the field so the suggestion strip can be
        // exercised without tapping through the keyboard.
        if let i = CommandLine.arguments.firstIndex(of: "-prefill"),
           i + 1 < CommandLine.arguments.count {
            textView.text = CommandLine.arguments[i + 1]
            panel?.updateSuggestions()
            panel?.syncShiftState()
        }
    }

    func textViewDidChange(_ textView: UITextView) { panel?.updateSuggestions() }
    func textViewDidChangeSelection(_ textView: UITextView) { panel?.updateSuggestions() }

    static func loadPredictor() -> Predictor? {
        // In the app the data lives in the embedded extension's bundle.
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "kal", withExtension: "dfa"),
            Bundle.main.builtInPlugInsURL?
                .appendingPathComponent("KukkuniiaatKeyboard.appex")
                .appendingPathComponent("kal.dfa"),
        ]
        guard let dfa = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) })
        else { NSLog("[Allaat] kal.dfa not found"); return nil }
        let files = KeyboardSettings.rankingFiles(beside: dfa)
        do {
            let p = try Predictor(dfaPath: dfa.path, freqPath: files.frq, bigramPath: files.bg)
            p.neural = KeyboardSettings.neuralModel(beside: dfa).flatMap { try? NeuralLM(path: $0) }
            return p
        }
        catch { NSLog("[Allaat] engine unavailable: %@", "\(error)"); return nil }
    }
}
