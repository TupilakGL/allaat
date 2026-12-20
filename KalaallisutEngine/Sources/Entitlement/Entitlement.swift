import Foundation

/// Whether the paid keyboard is unlocked, shared between the container app
/// and the keyboard extension via an App Group.
///
/// The extension never touches StoreKit and never makes a network call — it
/// only reads a boolean the app already wrote. That is what lets the
/// extension keep `RequestsOpenAccess = false`: the purchase flow lives
/// entirely in the app, and the two processes agree on the answer through
/// this one shared, local flag.
public enum Entitlement {
    /// Must match the App Group configured in both targets' entitlements files.
    public static let appGroupID = "group.com.allaat.app"
    private static let key = "kukkuniiaat.unlocked"
    private static let trialEndKey = "kukkuniiaat.trialEnds"

    /// The free trial's length (App Review 3.1.1: a free "7-day Trial"
    /// non-consumable, then the one-time unlock).
    public static let trialDays = 7

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    /// True once a successful one-time purchase (or restore) has been recorded.
    public static var isUnlocked: Bool {
        get { defaults?.bool(forKey: key) ?? false }
        set { defaults?.set(newValue, forKey: key) }
    }

    /// When the free trial ends (its start, from Apple's record of the free
    /// trial item, plus `trialDays`); nil if no trial was started.
    public static var trialEnds: Date? {
        get {
            guard let t = defaults?.object(forKey: trialEndKey) as? Double else { return nil }
            return Date(timeIntervalSince1970: t)
        }
        set {
            if let d = newValue { defaults?.set(d.timeIntervalSince1970, forKey: trialEndKey) }
            else { defaults?.removeObject(forKey: trialEndKey) }
        }
    }

    /// The end of a trial that starts at `start`.
    public static func trialEnd(startingAt start: Date) -> Date {
        start.addingTimeInterval(Double(trialDays) * 24 * 3600)
    }

    /// Whether the keyboard types: bought, or inside the free trial.
    public static func canType(unlocked: Bool = Entitlement.isUnlocked,
                               trialEnds: Date? = Entitlement.trialEnds, now: Date = Date()) -> Bool {
        unlocked || (trialEnds.map { now < $0 } ?? false)
    }

    /// Whole days left in a running trial, counting a part day as a day
    /// (7 right after starting, 1 on the last day); nil when no trial is
    /// running.
    public static func trialDaysLeft(trialEnds: Date? = Entitlement.trialEnds, now: Date = Date()) -> Int? {
        guard let end = trialEnds, now < end else { return nil }
        return Int((end.timeIntervalSince(now) / (24 * 3600)).rounded(.up))
    }
}
