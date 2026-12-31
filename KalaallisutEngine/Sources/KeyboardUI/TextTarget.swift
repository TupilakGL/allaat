#if canImport(UIKit)
import UIKit

/// Where typed text goes.
///
/// The extension writes to `UITextDocumentProxy`; the container app's preview
/// writes to a plain text view. Keeping the keyboard behind this protocol is
/// what lets the same code run — and be looked at — in both places.
/// What a field asks to be typed into it (from its keyboard type).
public enum FieldInput: Sendable {
    case text
    /// Numbers and punctuation: open on the number plane.
    case numbers
    /// Whole numbers only: the number pad.
    case integer
    /// Numbers with decimals: the number pad with a decimal separator.
    case decimal

    init(_ type: UIKeyboardType) {
        switch type {
        case .numberPad, .asciiCapableNumberPad: self = .integer
        case .decimalPad: self = .decimal
        case .numbersAndPunctuation: self = .numbers
        default: self = .text
        }
    }
}

@MainActor
public protocol TextTarget: AnyObject {
    func insert(_ text: String)
    func deleteBackward()
    /// Text immediately before the cursor, used to find the word being typed.
    var contextBefore: String { get }
    /// Text immediately after the cursor (as much as the app shares), for
    /// moving the cursor up and down a line.
    var contextAfter: String { get }
    /// Called when the globe key is tapped; nil in the preview.
    var switchKeyboard: (() -> Void)? { get }
    /// Called by the iPad's hide-keyboard key.
    var dismissKeyboard: (() -> Void)? { get }
    /// Moves the cursor by `offset` characters (negative: back), for the
    /// space-bar trackpad.
    func moveCursor(by offset: Int)
    /// Whether words typed here may be learned. False in fields that hold
    /// addresses, numbers, codes, card details or anything the app marked as
    /// not for autocorrection.
    var allowsLearning: Bool { get }
    /// A field the app marks as part of a login (username, email, password),
    /// where the strip offers the way to Password AutoFill.
    var isLoginField: Bool { get }
    /// What the field asks to be typed into it.
    var fieldInput: FieldInput { get }
    /// A field the app marks as an address or location, where a street name
    /// is likely even as the first word.
    var isAddressField: Bool { get }
    /// Whether sentences start with a capital here. False where the app asks
    /// for none, as for email addresses and user names.
    var wantsCapitals: Bool { get }
    /// The text selected in the field, if any (for copying).
    var selectedText: String? { get }
    /// Whether texts copied or pasted here may go in the clipboard history.
    /// False in fields for passwords, codes and card details.
    var keepsClipboard: Bool { get }
}

extension TextTarget {
    public var keepsClipboard: Bool { true }
    public var isAddressField: Bool { false }
    public var wantsCapitals: Bool { true }
}

/// Adapter for the real keyboard extension.
@MainActor
public final class ProxyTarget: TextTarget {
    private let proxy: UITextDocumentProxy
    public var switchKeyboard: (() -> Void)?
    public var dismissKeyboard: (() -> Void)?
    public init(proxy: UITextDocumentProxy, switchKeyboard: (() -> Void)?) {
        self.proxy = proxy
        self.switchKeyboard = switchKeyboard
    }
    public func insert(_ text: String) { proxy.insertText(text) }
    public func deleteBackward() { proxy.deleteBackward() }
    public func moveCursor(by offset: Int) { proxy.adjustTextPosition(byCharacterOffset: offset) }
    public var fieldInput: FieldInput { FieldInput(proxy.keyboardType ?? .default) }
    public var contextBefore: String { proxy.documentContextBeforeInput ?? "" }
    public var contextAfter: String { proxy.documentContextAfterInput ?? "" }

    /// iOS never shows a third-party keyboard in password fields; beyond
    /// that, don't learn where the field says the text is not prose.
    ///
    /// iOS gives third-party keyboards no "private browsing" signal (there is
    /// none in UITextInputTraits), so search and address bars — the most
    /// sensitive thing typed while browsing — are excluded outright, as is
    /// any field whose app switched off predictions or Writing Tools.
    /// What the app declares — or, for web forms that do not label their
    /// login fields (Safari guesses those only for the system keyboard), the
    /// email keyboard they ask for: a Lidarr login reported
    /// "keyboard=email autocorrect=no content=-" for its username field.
    public var isLoginField: Bool {
        if let c = proxy.textContentType ?? nil,
           [.username, .password, .newPassword, .emailAddress].contains(c) { return true }
        return proxy.keyboardType == .emailAddress
    }

    public var isAddressField: Bool {
        guard let c = proxy.textContentType ?? nil else { return false }
        return [.fullStreetAddress, .streetAddressLine1, .streetAddressLine2,
                .location, .addressCity].contains(c)
    }

    public var wantsCapitals: Bool { proxy.autocapitalizationType != UITextAutocapitalizationType.none }

    public var selectedText: String? { proxy.selectedText }

    public var keepsClipboard: Bool {
        if proxy.isSecureTextEntry == true { return false }
        guard let c = proxy.textContentType ?? nil else { return true }
        return ![.password, .newPassword, .oneTimeCode, .creditCardNumber,
                 .creditCardSecurityCode, .creditCardExpiration].contains(c)
    }

    public var allowsLearning: Bool {
        if proxy.isSecureTextEntry == true { return false }
        if proxy.autocorrectionType == .no { return false }
        if proxy.inlinePredictionType == .no { return false }
        if #available(iOS 18.0, *), proxy.writingToolsBehavior == UIWritingToolsBehavior.none {
            return false
        }
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress, .numberPad, .phonePad, .decimalPad,
             .asciiCapableNumberPad, .namePhonePad, .numbersAndPunctuation, .webSearch:
            return false
        default: break
        }
        if let c = proxy.textContentType ?? nil {
            let sensitive: [UITextContentType] = [
                .username, .password, .newPassword, .oneTimeCode, .emailAddress, .URL,
                .telephoneNumber, .creditCardNumber, .postalCode,
                .creditCardSecurityCode, .creditCardExpiration, .creditCardName,
            ]
            if sensitive.contains(c) { return false }
        }
        return true
    }
}

extension ProxyTarget {
    /// The host field's settings, for the diagnostic readout in the app.
    /// Settings only — never any text from the field.
    public var fieldTraits: String {
        func name<T>(_ v: T?) -> String { v.map { "\($0)" } ?? "-" }
        let kb: String = {
            switch proxy.keyboardType ?? .default {
            case .default: return "default"
            case .asciiCapable: return "ascii"
            case .numbersAndPunctuation: return "numbersPunct"
            case .URL: return "URL"
            case .numberPad: return "numberPad"
            case .phonePad: return "phonePad"
            case .namePhonePad: return "namePhone"
            case .emailAddress: return "email"
            case .decimalPad: return "decimal"
            case .twitter: return "twitter"
            case .webSearch: return "webSearch"
            case .asciiCapableNumberPad: return "asciiNumber"
            @unknown default: return "other"
            }
        }()
        func tri(_ raw: Int?) -> String { raw.map { ["default", "no", "yes"][max(0, min($0, 2))] } ?? "-" }
        var parts = [
            "keyboard=\(kb)",
            "autocorrect=\(tri(proxy.autocorrectionType?.rawValue))",
            "spellcheck=\(tri(proxy.spellCheckingType?.rawValue))",
            "predictions=\(tri(proxy.inlinePredictionType?.rawValue))",
            "return=\(name(proxy.returnKeyType?.rawValue))",
            "content=\((proxy.textContentType ?? nil)?.rawValue ?? "-")",
            "secure=\(proxy.isSecureTextEntry == true ? "yes" : "no")",
            "smartQuotes=\(tri(proxy.smartQuotesType?.rawValue))",
        ]
        if #available(iOS 18.0, *) {
            parts.append("writingTools=\(proxy.writingToolsBehavior.map { "\($0.rawValue)" } ?? "-")")
        }
        parts.append("learns=\(allowsLearning ? "yes" : "no")")
        return parts.joined(separator: " ")
    }
}

/// Adapter for the in-app preview.
@MainActor
public final class TextViewTarget: TextTarget {
    private weak var textView: UITextView?
    public var switchKeyboard: (() -> Void)? = nil
    public var dismissKeyboard: (() -> Void)? { { [weak self] in _ = self?.textView?.resignFirstResponder() } }
    public init(textView: UITextView) { self.textView = textView }
    public func insert(_ text: String) {
        textView?.insertText(text)
    }
    public func deleteBackward() { textView?.deleteBackward() }
    public func moveCursor(by offset: Int) {
        guard let tv = textView, let r = tv.selectedTextRange else { return }
        let p = tv.position(from: r.start, offset: offset) ?? (offset < 0 ? tv.beginningOfDocument : tv.endOfDocument)
        tv.selectedTextRange = tv.textRange(from: p, to: p)
    }
    public var allowsLearning: Bool { true }
    public var selectedText: String? {
        guard let tv = textView, let r = tv.selectedTextRange else { return nil }
        return tv.text(in: r)
    }
    public var isLoginField: Bool { false }
    public var fieldInput: FieldInput { FieldInput(textView?.keyboardType ?? .default) }
    public var contextBefore: String {
        guard let tv = textView, let r = tv.selectedTextRange else { return "" }
        return tv.text(in: tv.textRange(from: tv.beginningOfDocument, to: r.start)!) ?? ""
    }
    public var contextAfter: String {
        guard let tv = textView, let r = tv.selectedTextRange else { return "" }
        return tv.text(in: tv.textRange(from: r.end, to: tv.endOfDocument)!) ?? ""
    }
}
#endif
