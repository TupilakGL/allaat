import Foundation

/// User preferences the app sets and the keyboard extension reads, shared
/// through the same App Group as the unlock flag.
public enum KeyboardSettings {
    private static var defaults: UserDefaults? { UserDefaults(suiteName: Entitlement.appGroupID) }
    private static let hapticsKey = "kukkuniiaat.haptics"
    private static let glassKey = "kukkuniiaat.glassKeys"
    private static let themeKey = "kukkuniiaat.theme"
    private static let swipeKey = "kukkuniiaat.swipe"
    private static let placesKey = "kukkuniiaat.placeNames"
    private static let slipsKey = "kukkuniiaat.forgiveSlips"
    private static let clickKey = "kukkuniiaat.clickSound"
    private static let learningKey = "kukkuniiaat.learning"
    private static let resetKey = "kukkuniiaat.learning.reset"
    private static let aiRankingKey = "kukkuniiaat.aiRanking"
    private static let numberRowKey = "kukkuniiaat.numberRow"
    private static let clipboardKey = "kukkuniiaat.clipboard"
    private static let clipboardMinutesKey = "kukkuniiaat.clipboardMinutes"
    private static let nationalDayKey = "kukkuniiaat.nationalDayFlag"

    /// Haptic tap on each key press. On by default. Third-party keyboards
    /// cannot read the system's own Keyboard Feedback → Haptic switch, so the
    /// app offers its own.
    public static var hapticsEnabled: Bool {
        get { defaults?.object(forKey: hapticsKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: hapticsKey) }
    }

    /// The Liquid Glass look for the keys (iOS 26+), drawn statically (see
    /// KeyButton); off gives the flat keys.
    public static var glassKeys: Bool {
        get { defaults?.object(forKey: glassKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: glassKey) }
    }

    /// How the keys look: "ios" (like the iOS 27 system keyboard), "glass"
    /// or "flat". Until a theme is chosen, follows the older glass switch.
    public static var theme: String {
        get {
            let t = defaults?.string(forKey: themeKey) ?? (glassKeys ? "glass" : "flat")
            return t == "flatglass" ? "flat" : t   // Flat Glass was removed (build 17)
        }
        set { defaults?.set(newValue, forKey: themeKey) }
    }

    /// On 21 June, Greenland's National Day (Ullortuneq), the keyboard wears
    /// the flag theme (Erfalasorput) for the day. On by default.
    public static var nationalDayFlag: Bool {
        get { defaults?.object(forKey: nationalDayKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: nationalDayKey) }
    }

    /// The theme to show now: the one chosen, except on 21 June (the user's
    /// own calendar and time zone) when the National Day switch is on — then
    /// the flag. The choice itself is never changed, so the next day the
    /// keyboard is back to it.
    public static func activeTheme(chosen: String = KeyboardSettings.theme,
                                   nationalDay: Bool = KeyboardSettings.nationalDayFlag,
                                   now: Date = Date(), calendar: Calendar = .current) -> String {
        guard nationalDay else { return chosen }
        let d = calendar.dateComponents([.month, .day], from: now)
        return d.month == 6 && d.day == 21 ? "erfalasorput" : chosen
    }

    /// A row of digits 1–0 above the letters (the keyboard grows a row).
    /// Off by default, as on the system keyboard.
    public static var numberRow: Bool {
        get { defaults?.bool(forKey: numberRowKey) ?? false }
        set { defaults?.set(newValue, forKey: numberRowKey) }
    }

    /// The clipboard key beside the emoji key: tap to copy or paste, hold for
    /// the texts used lately. On by default; off also erases them.
    public static var clipboardKeyEnabled: Bool {
        get { defaults?.object(forKey: clipboardKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: clipboardKey) }
    }

    /// Minutes a text stays in the clipboard history: 1 or 3 (the default).
    public static var clipboardMinutes: Int {
        get { defaults?.integer(forKey: clipboardMinutesKey) == 1 ? 1 : 3 }
        set { defaults?.set(newValue, forKey: clipboardMinutesKey) }
    }

    /// Swipe to type: draw a word across the letters instead of tapping
    /// them. On by default, as on the system keyboard.
    public static var swipeTyping: Bool {
        get { defaults?.object(forKey: swipeKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: swipeKey) }
    }

    /// Offer Greenland's towns and settlements early while typing their name
    /// (see PlaceNames). On by default; off leaves predictions to the
    /// analyser alone.
    public static var placeNames: Bool {
        get { defaults?.object(forKey: placesKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: placesKey) }
    }

    /// Suggest the intended word despite one slip while typing (a
    /// neighbouring key, e/i, k/q, a missed double letter; see Slips.swift).
    /// On by default.
    /// The key-click sound: "system" (the iOS click), "deep", "soft" or
    /// "off". Defaults to the iOS click.
    public static var clickSound: String {
        get { defaults?.string(forKey: clickKey) ?? "system" }
        set { defaults?.set(newValue, forKey: clickKey) }
    }

    public static var forgiveSlips: Bool {
        get { defaults?.object(forKey: slipsKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: slipsKey) }
    }
}

extension KeyboardSettings {
    /// TEST: rank suggestions with the AI-generated prediction data
    /// (kal-ai.frq / kal-ai.bg, see tools/aidata/build_ai.py). Only words the
    /// analyser accepts are in it, so it changes the order of suggestions,
    /// never adds invalid words. On by default in the test builds.
    public static var aiRanking: Bool {
        get { defaults?.object(forKey: aiRankingKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: aiRankingKey) }
    }

    /// The ranking files to load next to kal.dfa: the AI test data when the
    /// switch is on and the files are there, else the plain ones.
    public static func rankingFiles(beside dfa: URL) -> (frq: String, bg: String?) {
        let dir = dfa.deletingLastPathComponent()
        let fm = FileManager.default
        if aiRanking {
            let frq = dir.appendingPathComponent("kal-ai.frq"), bg = dir.appendingPathComponent("kal-ai.bg")
            if fm.fileExists(atPath: frq.path) {
                return (frq.path, fm.fileExists(atPath: bg.path) ? bg.path : nil)
            }
        }
        let bg = dir.appendingPathComponent("kal.bg")
        return (dir.appendingPathComponent("kal.frq").path, fm.fileExists(atPath: bg.path) ? bg.path : nil)
    }

    /// The neural model (kal-neural.bin) next to kal.dfa, when the AI
    /// ranking switch is on and the file is there.
    public static func neuralModel(beside dfa: URL) -> String? {
        let f = dfa.deletingLastPathComponent().appendingPathComponent("kal-neural.bin")
        return aiRanking && FileManager.default.fileExists(atPath: f.path) ? f.path : nil
    }

    /// Learn from the user's typing, on the device. On by default, as on the
    /// system keyboard; off means nothing is learned and nothing learned is
    /// used.
    public static var learningEnabled: Bool {
        get { defaults?.object(forKey: learningKey) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: learningKey) }
    }

    /// The learned words live in the keyboard's own storage, which the app
    /// cannot reach, so "Forget learned words" is a request: the app writes a
    /// fresh token and the keyboard erases its store the next time it appears
    /// and sees a token it has not acted on yet.
    public static var learningResetToken: String? { defaults?.string(forKey: resetKey) }
    public static func requestLearningReset() {
        defaults?.set(UUID().uuidString, forKey: resetKey)
    }
}

/// What the keyboard extension last observed about its own environment,
/// written for the app to display. The app cannot ask iOS whether the user
/// granted Full Access; only the extension can see that.
public enum KeyboardDiagnostics {
    private static var defaults: UserDefaults? { UserDefaults(suiteName: Entitlement.appGroupID) }

    /// Whether the keyboard keeps its tester readouts (field settings, key
    /// timing, touch log, openings — never letters). Set by the app: on in TestFlight
    /// and Xcode builds, off in the App Store version, where nothing shows
    /// them.
    public static var enabled: Bool {
        get { defaults?.bool(forKey: "kukkuniiaat.diag.enabled") ?? false }
        set { defaults?.set(newValue, forKey: "kukkuniiaat.diag.enabled") }
    }

    /// Clears the tester readouts (when they are switched off).
    public static func clearReadouts() {
        for k in ["fields", "timing", "touches", "recognizers", "openings"] {
            defaults?.removeObject(forKey: "kukkuniiaat.diag." + k)
        }
    }

    public static func record(fullAccess: Bool) {
        defaults?.set(fullAccess, forKey: "kukkuniiaat.diag.fullAccess")
        defaults?.set(Date(), forKey: "kukkuniiaat.diag.seen")
    }
    /// The settings of the last few text fields the keyboard appeared in
    /// (keyboard type, autocorrect, content type… — never any text), newest
    /// first. For checking what a host app such as Safari reports, e.g. in a
    /// private tab versus a normal one.
    public static func recordField(_ traits: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        var list = fields
        if let last = list.first, last.hasSuffix(traits) { return }   // unchanged field
        list.insert("\(stamp)  \(traits)", at: 0)
        defaults?.set(Array(list.prefix(12)), forKey: "kukkuniiaat.diag.fields")
    }
    public static var fields: [String] { defaults?.stringArray(forKey: "kukkuniiaat.diag.fields") ?? [] }
    /// Main-thread time per key touch, as measured by the keyboard in its
    /// last session (written once when it disappears).
    public static func recordTiming(keys: Int, averageMs: Double, worstMs: Double) {
        guard keys > 0 else { return }
        defaults?.set([Double(keys), averageMs, worstMs, Date().timeIntervalSince1970], forKey: "kukkuniiaat.diag.timing")
    }
    public static var timing: (keys: Int, averageMs: Double, worstMs: Double, at: Date)? {
        guard let v = defaults?.array(forKey: "kukkuniiaat.diag.timing") as? [Double], v.count == 4 else { return nil }
        return (Int(v[0]), v[1], v[2], Date(timeIntervalSince1970: v[3]))
    }

    /// The keyboard's touch log (event kinds and timing, no letters) and the
    /// system gesture recognizers around it, from its last session.
    public static func recordTouches(_ log: [String], recognizers: [String]) {
        defaults?.set(log, forKey: "kukkuniiaat.diag.touches")
        defaults?.set(recognizers, forKey: "kukkuniiaat.diag.recognizers")
    }
    public static var touches: [String] { defaults?.stringArray(forKey: "kukkuniiaat.diag.touches") ?? [] }
    public static var recognizers: [String] { defaults?.stringArray(forKey: "kukkuniiaat.diag.recognizers") ?? [] }

    public static func clearFields() { defaults?.removeObject(forKey: "kukkuniiaat.diag.fields") }

    /// The last openings of the keyboard and the height it chose (see
    /// OpeningNotes; never any text), newest first. One that is written again
    /// starts with the same time and takes the place of the first.
    public static func recordOpening(_ entry: String) {
        defaults?.set(adding(entry, to: openings), forKey: "kukkuniiaat.diag.openings")
    }
    static func adding(_ entry: String, to list: [String]) -> [String] {
        let time = entry.prefix(16)
        return Array(([entry] + (list.first?.prefix(16) == time ? list.dropFirst() : list[...])).prefix(30))
    }
    public static var openings: [String] { defaults?.stringArray(forKey: "kukkuniiaat.diag.openings") ?? [] }
    public static func clearOpenings() { defaults?.removeObject(forKey: "kukkuniiaat.diag.openings") }

    /// nil until the keyboard has been shown at least once.
    public static var fullAccess: Bool? { defaults?.object(forKey: "kukkuniiaat.diag.fullAccess") as? Bool }
    public static var lastSeen: Date? { defaults?.object(forKey: "kukkuniiaat.diag.seen") as? Date }
}
