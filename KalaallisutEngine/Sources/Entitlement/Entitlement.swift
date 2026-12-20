import Foundation

/// Whether the keyboard may type, shared between the container app and the
/// keyboard extension via an App Group.
///
/// The extension never touches StoreKit and never makes a network call — it
/// only reads what the app already wrote. That is what lets the extension
/// keep `RequestsOpenAccess = false`: the purchase flow lives entirely in the
/// app, and the two processes agree on the answer through these shared,
/// local values.
///
/// Allaat is sold as a monthly subscription, with Apple's 7-day free trial
/// (an introductory offer) at the start. The app mirrors the subscription's
/// end date here each time it opens and whenever StoreKit reports a change.
public enum Entitlement {
    /// Must match the App Group configured in both targets' entitlements files.
    public static let appGroupID = "group.com.allaat.app"
    private static let key = "kukkuniiaat.unlocked"
    private static let trialEndKey = "kukkuniiaat.trialEnds"
    private static let subscribedUntilKey = "kukkuniiaat.subscribedUntil"
    private static let willRenewKey = "kukkuniiaat.willRenew"

    /// The free trial's length (the subscription's introductory offer).
    public static let trialDays = 7

    /// After the stored end date of a subscription that is set to renew, the
    /// keyboard keeps typing this long: the renewal happens at Apple while
    /// the app may not have been opened to record the new end date.
    public static let renewalGraceDays = 3

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    /// Unlocked without a subscription: TestFlight testers, and development
    /// builds. Never set by a purchase.
    public static var isUnlocked: Bool {
        get { defaults?.bool(forKey: key) ?? false }
        set { defaults?.set(newValue, forKey: key) }
    }

    /// When the free trial ends; nil if the trial was not used. Kept after
    /// the trial, so the keyboard can say the trial has ended.
    public static var trialEnds: Date? {
        get { date(trialEndKey) }
        set { setDate(newValue, trialEndKey) }
    }

    /// When the current subscription period (or the free trial) ends; nil
    /// if there is no subscription.
    public static var subscribedUntil: Date? {
        get { date(subscribedUntilKey) }
        set { setDate(newValue, subscribedUntilKey) }
    }

    /// The subscription is set to renew (not cancelled).
    public static var willRenew: Bool {
        get { defaults?.bool(forKey: willRenewKey) ?? false }
        set { defaults?.set(newValue, forKey: willRenewKey) }
    }

    private static func date(_ key: String) -> Date? {
        guard let t = defaults?.object(forKey: key) as? Double else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private static func setDate(_ d: Date?, _ key: String) {
        if let d { defaults?.set(d.timeIntervalSince1970, forKey: key) }
        else { defaults?.removeObject(forKey: key) }
    }

    /// The end of a trial that starts at `start`.
    public static func trialEnd(startingAt start: Date) -> Date {
        start.addingTimeInterval(Double(trialDays) * 24 * 3600)
    }

    /// Whether the keyboard types: unlocked for testing, or subscribed
    /// (free trial included). A subscription set to renew gets a few days'
    /// grace past its stored end, until the app records the renewal.
    public static func canType(unlocked: Bool = Entitlement.isUnlocked,
                               subscribedUntil: Date? = Entitlement.subscribedUntil,
                               willRenew: Bool = Entitlement.willRenew,
                               now: Date = Date()) -> Bool {
        if unlocked { return true }
        guard let end = subscribedUntil else { return false }
        let grace = willRenew ? Double(renewalGraceDays) * 24 * 3600 : 0
        return now < end.addingTimeInterval(grace)
    }

    /// Whole days left in a running trial, counting a part day as a day
    /// (7 right after starting, 1 on the last day); nil when no trial is
    /// running.
    public static func trialDaysLeft(trialEnds: Date? = Entitlement.trialEnds, now: Date = Date()) -> Int? {
        guard let end = trialEnds, now < end else { return nil }
        return Int((end.timeIntervalSince(now) / (24 * 3600)).rounded(.up))
    }
}
