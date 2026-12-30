#if canImport(UIKit)
import Foundation

/// What a key does when tapped.
public enum KeyAction: Equatable, Sendable {
    case character(String)
    case backspace
    case shift
    case space
    case `return`
    case nextKeyboard        // the globe key — required by iOS
    case plane(KeyPlane)     // switch to letters / numbers / symbols
    case dismissKeyboard     // iPad: hide the keyboard
    case closeNumpad         // slide the number pad away (see KeyboardPanel)
    case tab                 // the large iPad layout's tab key
    case capsLock            // the large iPad layout's caps lock key
    case clipboard           // tap: copy or paste; hold: the texts used lately
    case gap                 // empty space that indents a row; never a key
}

public enum KeyPlane: Sendable { case letters, numbers, symbols, emoji, numberPad }

/// Which key arrangement to use: the iPhone one, or the iPad's full-width
/// one (the iPad's small floating keyboard uses the iPhone arrangement, as the
/// system keyboard does).
///
/// `padLarge` is the 12.9" / 13" iPad's own arrangement: a number row on
/// top, tab and caps lock, æ ø å, and a return key two rows tall.
public enum LayoutStyle: Sendable { case phone, pad, padLarge }

/// A key and how much horizontal space it claims relative to a letter key.
public struct Key: Sendable {
    let action: KeyAction
    var width: CGFloat = 1.0
    var label: String? = nil     // overrides the derived label
    /// Letters offered by holding the key, as on the system keyboard.
    var alternates: [String] = []
    /// SF Symbol drawn instead of the text label.
    var symbol: String? = nil
    /// What the key types with shift on, drawn above its own character: the
    /// large iPad layout's "!" over "1".
    var shifted: String? = nil
    /// Reaches down over the row below (the large iPad layout's return key,
    /// which that row leaves a gap for).
    var spansTwoRows = false

    var displayLabel: String {
        if let label { return label }
        switch action {
        case .character(let c):   return c
        case .backspace:          return "⌫"
        case .shift:              return "⇧"
        case .space:              return ""             // blank, as on the system keyboard
        case .return:             return "⏎"
        case .nextKeyboard:       return "🌐"
        case .plane(.numbers):    return "123"
        case .plane(.symbols):    return "#+="
        case .plane(.letters):    return "ABC"
        case .plane(.emoji):      return "☺\u{FE0E}"      // fallback; drawn as the face.smiling symbol
        case .plane(.numberPad):  return "123"
        case .clipboard: return "⎘"     // fallback; drawn as a symbol
        case .dismissKeyboard:    return "⌄"                // fallback; drawn as a symbol
        case .closeNumpad:        return "›"                // fallback; drawn as a symbol
        case .tab:                return "⇥"
        case .capsLock:           return "⇪"
        case .gap:                return ""
        }
    }

    var isCharacter: Bool { if case .character = action { return true }; return false }
}

/// Keyboard layouts.
///
/// Based on the Danish keyboard Greenland uses, minus the keys Kalaallisut
/// rarely needs: æ, ø and å appear only in Danish names and loanwords, so
/// they live under a long press on a and o (as accents do on the system
/// keyboard) and give their row space back to the letters people type every
/// day. What remains is the plain QWERTY shape, middle row indented.
/// Everything below is plain data — reshaping the keyboard means editing this
/// file and nothing else.
public enum Layout {
    /// `globe`: whether iOS asks for a globe key. On iPad its width goes to
    /// the space bar when it is absent; on iPhone the row simply spreads out.
    /// `decimal`: the separator key of the number pad (nil: whole numbers);
    /// `calculatorOrder`: the pad with 7 8 9 on top.
    /// `numberRow`: digits 1–0 above the letters (the large iPad has them
    /// anyway).
    static func rows(for plane: KeyPlane, style: LayoutStyle = .phone, globe: Bool = true,
                     decimal: String? = nil, calculatorOrder: Bool = false,
                     numberRow: Bool = false) -> [[Key]] {
        if numberRow, plane == .letters, style != .padLarge {
            return [chars("1234567890")] + rows(for: plane, style: style, globe: globe)
        }
        switch (plane, style) {
        case (.emoji, _):          return []     // drawn by EmojiView, not keys
        case (.numberPad, _):      return numberPad(decimal: decimal, calculatorOrder: calculatorOrder)
        case (.letters, .phone):   return letters
        case (.numbers, .phone):   return numbers
        case (.symbols, .phone):   return symbols
        case (.letters, .pad):     return padLetters(globe: globe)
        case (.numbers, .pad):     return padNumbers(globe: globe)
        case (.symbols, .pad):     return padSymbols(globe: globe)
        case (.letters, .padLarge): return largeLetters(globe: globe)
        case (.numbers, .padLarge), (.symbols, .padLarge): return largeNumbers(globe: globe)
        }
    }

    /// Adds the clipboard key beside the emoji key. On iPad, where the rows
    /// line up, the space bar gives it its width; on iPhone the bottom row
    /// simply spreads out.
    static func addingClipboard(to rows: [[Key]], style: LayoutStyle) -> [[Key]] {
        guard var row = rows.last,
              let emoji = row.firstIndex(where: { $0.action == .plane(.emoji) }) else { return rows }
        let width = row[emoji].width
        row.insert(Key(action: .clipboard, width: width, symbol: "clipboard"), at: emoji + 1)
        if style != .phone, let space = row.firstIndex(where: { $0.action == .space }) {
            row[space].width -= width
        }
        return rows.dropLast() + [row]
    }

    /// iPhones where iOS draws the globe below the keyboard: 123, emoji and
    /// return as wide as on the system keyboard, so they stay put when
    /// switching; the clipboard key takes its room from the space bar.
    static func withSystemBottomRow(_ rows: [[Key]]) -> [[Key]] {
        guard var row = rows.last,
              let space = row.firstIndex(where: { $0.action == .space }),
              let ret = row.firstIndex(where: { $0.action == .return }) else { return rows }
        row[ret].width = 2.5
        row[space].width = row.contains { $0.action == .clipboard } ? 3.75 : 5
        return rows.dropLast() + [row]
    }

    /// Long-press letters, keyed by the lowercase base letter: the ones
    /// Apple's own keyboard offers, in Apple's order — except that å, æ
    /// (on a) and ø (on o) come first, where Allaat has always had them.
    static let accents: [String: [String]] = [
        "a": ["å", "æ", "à", "á", "â", "ä", "ã", "ā"],
        "c": ["ç", "ć", "č"],
        "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["î", "ï", "í", "ī", "į", "ì"],
        "l": ["ł"],
        "n": ["ñ", "ń"],
        "o": ["ø", "ô", "ö", "ò", "ó", "œ", "ō", "õ"],
        "s": ["ß", "ś", "š"],
        "u": ["û", "ü", "ù", "ú", "ū"],
        "y": ["ÿ"],
        "z": ["ž", "ź", "ż"],
    ]

    /// Long-press extras on the number and symbol keys, as on Apple's
    /// keyboard (dashes, quotation marks, Spanish ¿ ¡, other currencies…).
    static let punctuation: [String: [String]] = [
        "-": ["–", "—", "•"],
        "/": ["\\"],
        "&": ["§"],
        ".": ["…"],
        "?": ["¿"],
        "!": ["¡"],
        "\"": ["„", "“", "”", "«", "»"],
        "'": ["’", "‘", "‚", "`"],
        "%": ["‰"],
        "0": ["°"],
        "kr": ["€", "$", "£", "¥", "¢", "₩", "₽"],
        "$": ["€", "£", "¥", "¢", "₩", "₽"],
        "€": ["$", "£", "¥", "¢", "₩", "₽"],
    ]

    /// Everything a key offers on a long press.
    static func extras(_ c: String) -> [String] { accents[c] ?? punctuation[c] ?? [] }

    private static func chars(_ s: String) -> [Key] {
        s.map { Key(action: .character(String($0)), alternates: extras(String($0))) }
    }

    private static let sliver = Key(action: .gap, width: 0.2)

    static let letters: [[Key]] = [
        chars("qwertyuiop"),
        [Key(action: .gap, width: 0.5)] + chars("asdfghjkl") + [Key(action: .gap, width: 0.5)],
        // shift and delete 1.3 keys wide with a little room beside them, as
        // on the system keyboard; touches in that room go to the nearest key
        [Key(action: .shift, width: 1.3), sliver] + chars("zxcvbnm") + [sliver, Key(action: .backspace, width: 1.3)],
        bottomRow(plane: .numbers),
    ]

    static let numbers: [[Key]] = [
        chars("1234567890"),
        chars("-/:;()") + [key("kr"), key("&"), key("@"), key("\"")],
        [Key(action: .plane(.symbols), width: 1.3), sliver] + chars(".,?!'").map { $0.withWidth(1.4) } +
            [sliver, Key(action: .backspace, width: 1.3)],
        bottomRow(plane: .letters),
    ]

    static let symbols: [[Key]] = [
        chars("[]{}#%^*+="),
        chars("_\\|~<>") + [key("€"), key("$"), key("£"), key("·")],
        [Key(action: .plane(.numbers), width: 1.3), sliver] + chars(".,?!'").map { $0.withWidth(1.4) } +
            [sliver, Key(action: .backspace, width: 1.3)],
        bottomRow(plane: .letters),
    ]

    /// As on the system keyboard: plane switch, emoji, (globe), space, return.
    /// No full-stop key — double space types ". ", and "." is on 123.
    private static func bottomRow(plane: KeyPlane) -> [Key] {
        [
            Key(action: .plane(plane), width: 1.25),
            Key(action: .plane(.emoji), width: 1.25, symbol: "face.smiling"),
            Key(action: .nextKeyboard, width: 1.25),
            Key(action: .space, width: 4.25),
            Key(action: .return, width: 2.0),
        ]
    }
    /// The number pad that slides in beside the letters when 123 is held:
    /// a comma by the 0, the decimal mark in Greenland and Denmark. In
    /// calculator order (the default) 7 8 9 is on top; holding "," switches.
    static func numpad(calculatorOrder: Bool) -> [[Key]] {
        let digits = [chars("789"), chars("456"), chars("123")]
        return (calculatorOrder ? digits : digits.reversed()) +
            [[key(",", []), key("0", []), Key(action: .closeNumpad, symbol: "chevron.right")]]   // holding these reorders the pad
    }

    /// The pad shown where a field asks for numbers only (an amount, a code),
    /// as the system keyboard does: digits in a 3 × 4 grid, the decimal
    /// separator bottom left for decimal fields (empty for whole numbers),
    /// delete bottom right. In calculator order 7 8 9 is on top and 1 2 3
    /// just above the bottom row, as many are used to from calculators.
    static func numberPad(decimal: String?, calculatorOrder: Bool = false) -> [[Key]] {
        // no long-press extras here: holding 0 or the decimal key reorders the pad
        let digits = [chars("123"), chars("456"), chars("789")]
        return (calculatorOrder ? digits.reversed() : digits) +
            [[decimal.map { key($0, []) } ?? Key(action: .gap), key("0", []), Key(action: .backspace)]]
    }

    // MARK: - iPad

    // The iPad arrangement, as on the system keyboard: delete ends the top
    // row, return the middle one, shift on both sides of the bottom letters
    // with "," and "." beside them (hold for "!" and "?"), and the bottom
    // row ends with a key that hides the keyboard. Every row is 11.5 letter
    // keys wide, so the rows line up.

    private static func key(_ c: String, _ alternates: [String]? = nil) -> Key {
        Key(action: .character(c), alternates: alternates ?? extras(c))
    }

    private static func padLetters(globe: Bool) -> [[Key]] {
        [
            chars("qwertyuiop") + [Key(action: .backspace, width: 1.5)],
            [Key(action: .gap, width: 0.5)] + chars("asdfghjkl") + [Key(action: .return, width: 2.0)],
            [Key(action: .shift, width: 1.0)] + chars("zxcvbnm") + [key(",", ["!"]), key(".", ["?"])] +
                [Key(action: .shift, width: 1.5)],
            padBottomRow(plane: .numbers, globe: globe),
        ]
    }

    private static func padNumbers(globe: Bool) -> [[Key]] {
        [
            chars("1234567890") + [Key(action: .backspace, width: 1.5)],
            [Key(action: .gap, width: 0.5)] + chars("-/:;()") + [key("kr"), key("&"), key("@")] +
                [Key(action: .return, width: 2.0)],
            [Key(action: .plane(.symbols), width: 1.0)] + chars(".,?!'\"%*+") +
                [Key(action: .plane(.symbols), width: 1.5)],
            padBottomRow(plane: .letters, globe: globe),
        ]
    }

    private static func padSymbols(globe: Bool) -> [[Key]] {
        [
            chars("[]{}#%^*+=") + [Key(action: .backspace, width: 1.5)],
            [Key(action: .gap, width: 0.5)] + chars("_\\|~<>") + [key("€"), key("$"), key("£")] +
                [Key(action: .return, width: 2.0)],
            [Key(action: .plane(.numbers), width: 1.0)] + chars(".,?!'\"·°§") +
                [Key(action: .plane(.numbers), width: 1.5)],
            padBottomRow(plane: .letters, globe: globe),
        ]
    }

    /// Plane switch on both sides of the space bar, as on the iPad's own
    /// keyboard; return is on the middle row instead.
    private static func padBottomRow(plane: KeyPlane, globe: Bool) -> [Key] {
        [Key(action: .plane(plane), width: 1.25),
         Key(action: .plane(.emoji), width: 1.25, symbol: "face.smiling")] +
        (globe ? [Key(action: .nextKeyboard, width: 1.25)] : []) +
        [Key(action: .space, width: globe ? 5.25 : 6.5),
         Key(action: .plane(plane), width: 1.25),
         Key(action: .dismissKeyboard, width: 1.25, symbol: "keyboard.chevron.compact.down")]
    }

    // MARK: - large iPad

    // The 12.9" / 13" iPad's own arrangement, as on Apple's Danish keyboard
    // there: a number row (shift types the character drawn above), tab, caps
    // lock, æ ø å on their own keys, and return two rows tall. Every row is
    // 14.5 letter keys wide. Apple's "¨" (a dead key) is left off the "@"
    // key: a bare "¨" is no use without the accent composing.

    private static func dual(_ low: String, _ up: String, width: CGFloat = 1) -> Key {
        Key(action: .character(low), width: width, alternates: [up], shifted: up)
    }

    private static func largeLetters(globe: Bool) -> [[Key]] {
        [
            [dual("kr", "§"), dual("1", "!"), dual("2", "\""), dual("3", "#"), dual("4", "€"),
             dual("5", "%"), dual("6", "&"), dual("7", "/"), dual("8", "("), dual("9", ")"),
             dual("0", "="), dual("+", "?"), dual("´", "`"), Key(action: .backspace, width: 1.5)],
            [Key(action: .tab, width: 1.5, symbol: "arrow.right.to.line")] + chars("qwertyuiopå") +
                [key("@").withWidth(1.25), Key(action: .return, width: 0.75, spansTwoRows: true)],
            [Key(action: .capsLock, width: 1.75)] + chars("asdfghjklæø") + [dual("'", "*")] +
                [Key(action: .gap, width: 0.75)],
            [Key(action: .shift, width: 1.25), dual("<", ">")] + chars("zxcvbnm") +
                [dual(",", ";"), dual(".", ":"), dual("-", "_"), Key(action: .shift, width: 2.25)],
            largeBottomRow(plane: .numbers, globe: globe),
        ]
    }

    private static func largeNumbers(globe: Bool) -> [[Key]] {
        [
            [key("`")] + chars("1234567890") + [key("<"), key(">"), Key(action: .backspace, width: 1.5)],
            [Key(action: .tab, width: 1.5, symbol: "arrow.right.to.line")] + chars("[]{}#%^*+=~") +
                [key("\\").withWidth(1.25), Key(action: .return, width: 0.75, spansTwoRows: true)],
            [Key(action: .gap, width: 1.75)] + chars("-/:;()") +
                [key("kr"), key("&"), key("@"), key("\""), key("€"), key("$"), Key(action: .gap, width: 0.75)],
            [Key(action: .gap, width: 1.25)] + chars(".,?!'_|") + [key("£"), key("·"), key("°"), key("§")] +
                [Key(action: .gap, width: 2.25)],
            largeBottomRow(plane: .letters, globe: globe),
        ]
    }

    /// Globe first, as on Apple's keyboard; the dictation key there is the
    /// emoji key here (iOS keeps dictation to its own keyboard).
    private static func largeBottomRow(plane: KeyPlane, globe: Bool) -> [Key] {
        let label = plane == .letters ? "ABC" : ".?123"
        return (globe ? [Key(action: .nextKeyboard, width: 1.375)] : []) + [
            Key(action: .plane(plane), width: 1.375, label: label),
            Key(action: .plane(.emoji), width: 1.375, symbol: "face.smiling"),
            Key(action: .space, width: globe ? 6.125 : 7.5),
            Key(action: .plane(plane), width: 2.125, label: label),
            Key(action: .dismissKeyboard, width: 2.125, symbol: "keyboard.chevron.compact.down"),
        ]
    }
}

extension Key {
    func withWidth(_ w: CGFloat) -> Key { var k = self; k.width = w; return k }
}
#endif
