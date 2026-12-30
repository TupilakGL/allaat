#if canImport(UIKit)
import UIKit

/// How the keys look (the app's Theme choice).
public enum KeyTheme: String, CaseIterable, Sendable {
    /// Like the iOS 27 system keyboard: solid keys, function keys the same
    /// colour as letters, the system's symbols.
    case ios
    /// Like iOS 27 on a real iPhone: see-through, the system's own glass
    /// behind the keys (tinted by the wallpaper, as Apple's keyboard is).
    /// The live glass costs render time — this is the slower theme.
    case iosGlass = "iosglass"
    /// The Liquid Glass look (static; see KeyButton).
    case glass
    /// Plain flat keys, function keys darker.
    case flat
    /// Raised 3D keycaps with a blue return key; a pressed key sinks into
    /// the keyboard (see KeycapFace).
    case keycaps
    /// Keycaps that stand taller and sink deeper when pressed.
    case deepKeycaps = "deepkeycaps"
    /// The iOS 27 keys, but each press lights the key in colour — a glowing
    /// rim that fades out after the finger lifts (see KeyButton).
    case glow
    /// Erfalasorput, Greenland's flag, drawn behind the keys (see
    /// FlagBackground). Every key has an outline so it stands out on both
    /// the white and the red half. Also worn on 21 June (National Day).
    case erfalasorput
    /// Cool grey with white keys on a crisp edge, function keys a darker
    /// grey: the classic phone keyboard (see ClassicFace).
    case classic
}

/// The keyboard's colours, in one place.
///
/// On iOS 26+ the system draws a frame of its own around a third-party
/// keyboard: a band above it and the globe / dictation row below. The
/// background matches that frame so the two read as one surface — measured
/// on an iPhone Air in dark mode (Messages): RGB 31, 31, 31. The keyboard's
/// own background has to stay opaque (see KeyboardPanel), so it cannot simply
/// let the frame's glass show through.
///
/// Key colours are chosen against that background; in dark mode a letter key
/// comes out the same grey whether it is flat or glass.
enum KeyboardColors {
    private static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    static let background = dynamic(light: rgb(229, 229, 234), dark: rgb(31, 31, 31))

    static let key = dynamic(light: .white, dark: rgb(69, 69, 70))
    static let specialKey = dynamic(light: rgb(199, 199, 204), dark: rgb(49, 49, 50))
    static let pressedKey = dynamic(light: rgb(174, 174, 178), dark: rgb(102, 102, 104))

    // The iOS 27 theme: measured from the system keyboard (iOS 27
    // simulator). Every key — letters and function keys alike — is one solid
    // colour with no rim, highlight or shadow.
    static let iosBackground = dynamic(light: rgb(226, 227, 232), dark: rgb(32, 32, 32))
    static let iosKey = dynamic(light: .white, dark: rgb(68, 68, 68))
    static let iosPressedKey = dynamic(light: rgb(188, 191, 199), dark: rgb(108, 108, 110))
    // iOS 27 Glass: keys a light veil over the system's glass. On a real
    // iPhone (dark mode, light wallpaper) Apple's keys measured 81 over 50:
    // white at (81 − 50) / (255 − 50) ≈ 15%.
    static let iosGlassKey = dynamic(light: UIColor(white: 1, alpha: 0.85), dark: UIColor(white: 1, alpha: 0.15))
    static let iosGlassPressedKey = dynamic(light: UIColor(white: 0, alpha: 0.16), dark: UIColor(white: 1, alpha: 0.32))

    // The Glow theme: always dark, nearly black between the keys so the
    // light under a pressed key shows in the gaps.
    static let glowBackground = rgb(14, 14, 18)
    static let glowKey = rgb(38, 38, 44)
    // Erfalasorput: the flag's red (#C8102E) and a dark red (#7A0A1C) for
    // letters, outlines and the action keys.
    static let flagRed = rgb(200, 16, 46)
    static let flagDarkRed = rgb(122, 10, 28)
    static let flagKey = UIColor(white: 1, alpha: 0.85)
    static let flagPressedKey = rgb(247, 193, 201)
    static let flagSpecialKey = rgb(122, 10, 28).withAlphaComponent(0.85)
    static let flagPressedSpecialKey = rgb(79, 6, 18)

    // Classic: measured from the user's pictures (light); the dark side keeps
    // the same steps between background, keys and function keys.
    static let classicTop = dynamic(light: rgb(225, 230, 234), dark: rgb(38, 40, 44))
    static let classicBottom = dynamic(light: rgb(207, 212, 214), dark: rgb(28, 30, 33))
    static let classicKey = dynamic(light: rgb(254, 254, 254), dark: rgb(92, 95, 101))
    static let classicSpecialKey = dynamic(light: rgb(190, 195, 202), dark: rgb(60, 63, 69))
    static let classicPressedKey = dynamic(light: rgb(210, 215, 220), dark: rgb(122, 126, 133))
    static let classicPressedSpecialKey = dynamic(light: rgb(164, 170, 178), dark: rgb(84, 88, 95))
    static let classicEdge = dynamic(light: rgb(163, 168, 172), dark: rgb(14, 15, 17))
    static let classicSpecialEdge = dynamic(light: rgb(137, 142, 147), dark: rgb(14, 15, 17))
    // its delete slider
    static let classicBlue = rgb(18, 102, 249)
    static let classicTrack = dynamic(light: rgb(191, 200, 204), dark: rgb(60, 63, 69))
    static let classicTrail = dynamic(light: rgb(188, 215, 250), dark: rgb(38, 66, 112))

    /// The Glow theme's colours: one is picked for each press.
    static let glowColors: [UIColor] = [
        rgb(168, 85, 247),   // violet
        rgb(99, 102, 241),   // indigo
        rgb(59, 130, 246),   // blue
        rgb(45, 212, 191),   // teal
        rgb(236, 72, 153),   // pink
        rgb(226, 232, 240),  // white
    ]

    /// Key preview and long-press popups: lighter than the keys in dark mode,
    /// as on the system keyboard, so they stand out from what they cover.
    static let popup = dynamic(light: .white, dark: rgb(84, 84, 86))
}
#endif
