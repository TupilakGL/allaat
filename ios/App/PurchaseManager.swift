import Foundation
import StoreKit
import Entitlement

/// Sells the Allaat subscription and mirrors it into the shared App Group
/// values the keyboard extension reads.
///
/// One auto-renewable subscription, 80 kr a month, for one person (Family
/// Sharing off), with a 7-day free trial as Apple's introductory offer: the
/// trial is part of the subscription, so Apple shows its terms, ends it, and
/// remembers that an Apple ID has used it.
///
/// Allaat's source is public under GPL-3.0 (github.com/TupilakGL/allaat), so
/// anyone may build it without this check; what is sold here is the App
/// Store copy. Oqaasileriffik's App Store exception for lang-kal
/// (LICENSE.exception.md) covers distribution through the App Store.
///
/// The keyboard extension cannot ask StoreKit, so the app records the end
/// of the current period each time it opens and whenever StoreKit reports a
/// change. A renewal at Apple while the app stays closed is covered by a few
/// days' grace in `Entitlement.canType`.
@MainActor
public final class PurchaseManager: ObservableObject {
    public nonisolated static let productID = "com.allaat.app.monthly"

    @Published public private(set) var product: Product?
    /// This Apple ID may still have the free trial.
    @Published public private(set) var isEligibleForTrial = false
    /// When the free trial ends (or ended); nil if it was not used.
    @Published public private(set) var trialEnds: Date? = Entitlement.trialEnds
    /// When the current subscription period ends; nil without a subscription.
    @Published public private(set) var subscribedUntil: Date? = Entitlement.subscribedUntil
    /// The subscription is set to renew.
    @Published public private(set) var willRenew: Bool = Entitlement.willRenew
    /// Unlocked without a subscription (TestFlight testers, development).
    @Published public private(set) var isUnlocked: Bool = Entitlement.isUnlocked
    @Published public private(set) var isLoading = false
    @Published public var lastError: String?
    /// When a tester started "testing as a new customer"; nil when not.
    @Published public private(set) var newCustomerSince: Date? = PurchaseManager.storedNewCustomerSince

    private var updateListenerTask: Task<Void, Never>?

    public init() {
        updateListenerTask = listenForTransactionUpdates()
        Task { await refresh() }
    }

    deinit { updateListenerTask?.cancel() }

    /// Everything again from Apple's records: the product, the subscription,
    /// the tester unlock. Run at launch and each time the app comes forward.
    public func refresh() async {
        if product == nil { await loadProduct() }
        await refreshEntitlement()
        await unlockForBeta()
    }

    public func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
            await refreshTrialEligibility()
        } catch {
            lastError = AppText.t("buy.error.load", ["error": error.localizedDescription])
        }
    }

    private func refreshTrialEligibility() async {
        guard let sub = product?.subscription,
              sub.introductoryOffer?.paymentMode == .freeTrial else {
            isEligibleForTrial = false
            return
        }
        isEligibleForTrial = await sub.isEligibleForIntroOffer
    }

    /// Subscribes; starts with the free trial when this Apple ID may have it
    /// (Apple decides and shows it on its payment sheet).
    public func subscribe() async {
        guard let product else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                record(transaction)
                await transaction.finish()
                await refreshEntitlement()
            case .userCancelled:
                break
            case .pending:
                lastError = AppText.t("buy.error.pending")
            @unknown default:
                break
            }
        } catch {
            lastError = AppText.t("buy.error.failed", ["error": error.localizedDescription])
        }
    }

    /// The keyboard types: subscribed (trial included), or unlocked for testing.
    public var canType: Bool {
        Entitlement.canType(unlocked: isUnlocked, subscribedUntil: subscribedUntil, willRenew: willRenew)
    }

    /// Inside the free trial right now.
    public var isInTrial: Bool {
        guard let end = trialEnds, let until = subscribedUntil else { return false }
        return end == until && Date() < end
    }

    /// A trial was had and the subscription is not running.
    public var trialEnded: Bool { trialEnds != nil && !canType }

    public func restore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            // Restoring counts every purchase, also in a new-customer test:
            // that is what a customer with an earlier purchase would see.
            await refreshEntitlement(countingAll: true)
            await unlockForBeta()
            if !canType { lastError = AppText.t("buy.error.notfound") }
        } catch {
            lastError = AppText.t("buy.error.restore", ["error": error.localizedDescription])
        }
    }

    /// Re-derives the subscription from StoreKit's current entitlements —
    /// the source of truth is Apple's; the App Group values are a local
    /// mirror the extension can read without StoreKit or network access.
    public func refreshEntitlement(countingAll: Bool = false) async {
        var until: Date?
        var trialEnd: Date?
        for await result in Transaction.currentEntitlements {
            guard let t = try? checkVerified(result), t.productID == Self.productID,
                  t.revocationDate == nil, let end = t.expirationDate else { continue }
            guard countingAll || countsInTest(t.purchaseDate) else { continue }
            if until.map({ end > $0 }) ?? true { until = end }
            if Self.isIntroductory(t) { trialEnd = end }
        }
        var renews = false
        if until != nil, let statuses = try? await product?.subscription?.status {
            for status in statuses {
                if case .verified(let info) = status.renewalInfo, info.willAutoRenew { renews = true }
            }
        }
        setSubscription(until: until, willRenew: renews)
        if let trialEnd { setTrialEnds(trialEnd) }
        await refreshTrialEligibility()
    }

    /// A transaction just bought: its period counts at once.
    private func record(_ t: Transaction) {
        guard t.productID == Self.productID, let end = t.expirationDate else { return }
        setSubscription(until: end, willRenew: true)
        if Self.isIntroductory(t) { setTrialEnds(end) }
    }

    private func setSubscription(until: Date?, willRenew renews: Bool) {
        Entitlement.subscribedUntil = until
        Entitlement.willRenew = renews
        subscribedUntil = until
        willRenew = renews
    }

    private func setTrialEnds(_ end: Date?) {
        Entitlement.trialEnds = end
        trialEnds = end
    }

    private nonisolated static func isIntroductory(_ t: Transaction) -> Bool {
        if #available(iOS 17.2, macOS 14.2, *) {
            return t.offer?.type == .introductory
        }
        return t.offerType == .introductory
    }

    /// TestFlight testers get the keyboard unlocked: a tester should test
    /// the keyboard, not the purchase. Only a TestFlight install reports the
    /// sandbox environment (App Store installs say production, builds from
    /// Xcode say xcode), so this never unlocks a released copy.
    public func unlockForBeta() async {
        guard !isUnlocked, newCustomerSince == nil else { return }
        if Self.isTestFlightInstall { return setUnlocked(true) }
        // The App Store's own record, when the receipt file says nothing.
        if case .verified(let t) = try? await AppTransaction.shared, t.environment == .sandbox {
            setUnlocked(true)
        }
    }

    /// A TestFlight install carries a sandbox receipt; an App Store one a
    /// normal receipt; a build from Xcode none. Read locally, with no network
    /// — the first beta asked the App Store instead, and a tester behind a VPN
    /// was shown the purchase screen.
    public nonisolated static var isTestFlightInstall: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    private func setUnlocked(_ value: Bool) {
        Entitlement.isUnlocked = value
        isUnlocked = value
    }

    // MARK: Testing as a new customer (TestFlight and development only)

    /// Testers may switch off their automatic unlock to see what a new
    /// customer sees. Never in an App Store copy.
    public nonisolated static var testingAllowed: Bool {
        #if DEBUG
        return true
        #else
        return isTestFlightInstall
        #endif
    }

    private nonisolated static let newCustomerKey = "kukkuniiaat.test.newCustomerSince"

    private nonisolated static var storedNewCustomerSince: Date? {
        guard testingAllowed else { return nil }
        return UserDefaults(suiteName: Entitlement.appGroupID)?.object(forKey: newCustomerKey) as? Date
    }

    private func setNewCustomerSince(_ date: Date?) {
        let defaults = UserDefaults(suiteName: Entitlement.appGroupID)
        if let date { defaults?.set(date, forKey: Self.newCustomerKey) }
        else { defaults?.removeObject(forKey: Self.newCustomerKey) }
        newCustomerSince = date
    }

    public var isTestingAsNewCustomer: Bool { newCustomerSince != nil }

    /// Locks the keyboard and forgets the subscription, as for a new
    /// customer. Purchases made before this moment are ignored until the
    /// test stops. Whether the free trial is offered is Apple's answer for
    /// the tester's Apple ID.
    public func startTestingAsNewCustomer() {
        guard Self.testingAllowed else { return }
        setNewCustomerSince(Date())
        setUnlocked(false)
        setSubscription(until: nil, willRenew: false)
        setTrialEnds(nil)
        lastError = nil
    }

    /// Back to the tester unlock.
    public func stopTestingAsNewCustomer() async {
        setNewCustomerSince(nil)
        setTrialEnds(nil)
        lastError = nil
        await refreshEntitlement()
        await unlockForBeta()
    }

    /// Ends a test trial at once, to see the keyboard lock as after a
    /// cancelled trial. A later renewal from Apple counts again.
    public func endTrialForTesting() {
        guard isTestingAsNewCustomer, isInTrial else { return }
        let past = Date().addingTimeInterval(-60)
        setNewCustomerSince(Date())
        setSubscription(until: past, willRenew: false)
        setTrialEnds(past)
    }

    /// Outside a test every purchase counts; in one, only those made since.
    fileprivate func countsInTest(_ date: Date) -> Bool {
        newCustomerSince.map { date >= $0 } ?? true
    }

    #if DEBUG
    /// Development only — compiled out of Release builds. Writes the same
    /// shared values a real purchase would, so the app -> App Group ->
    /// keyboard extension path can be tested without the store.
    public func debugSetUnlocked(_ value: Bool) { setUnlocked(value) }

    /// Development only: a subscription ending at `until` (nil: none);
    /// `trial` marks it as the free trial.
    public func debugSetSubscription(until: Date?, trial: Bool) {
        setSubscription(until: until, willRenew: false)
        setTrialEnds(trial ? until : nil)
    }
    #endif

    private func listenForTransactionUpdates() -> Task<Void, Never> {
        Task.detached { [weak self] in
            for await result in Transaction.updates {
                // Renewals, cancellations, refunds, expiry: re-read them all.
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refreshEntitlement()
            }
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified: throw StoreError.failedVerification
        case .verified(let safe): return safe
        }
    }

    enum StoreError: Error { case failedVerification }
}
