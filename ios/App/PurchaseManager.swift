import Foundation
import StoreKit
import Entitlement

/// Buys the one-time unlock and records it into the shared App Group flag
/// the keyboard extension reads.
///
/// Deliberately a **non-consumable purchase**, not a subscription: GPL-3.0
/// permits charging money for conveying a copy of GPL-covered software, but a
/// subscription that disables functionality when payment lapses acts as an
/// additional restriction on using that code — which GPL does not permit.
/// "Pay once, it's yours" has no such problem.
///
/// Family Sharing is on for the product: one purchase unlocks the keyboard
/// for everyone in the buyer's Apple family group (up to six people), each
/// on their own Apple ID. StoreKit lists a family member's purchase among
/// `currentEntitlements` like the user's own, marked `.familyShared`.
@MainActor
public final class PurchaseManager: ObservableObject {
    public nonisolated static let productID = "com.allaat.app.unlock"
    /// The free trial: a non-consumable at price 0 named "7-day Trial", as
    /// App Review 3.1.1 asks of a non-subscription app. Buying it starts the
    /// trial; Apple's record of it (its purchase date) survives reinstalling,
    /// so a trial can be had once per Apple ID. Not family-shareable.
    public nonisolated static let trialProductID = "com.allaat.app.trial7"

    @Published public private(set) var product: Product?
    @Published public private(set) var trialProduct: Product?
    /// When the free trial ends; nil if none was started.
    @Published public private(set) var trialEnds: Date? = Entitlement.trialEnds
    @Published public private(set) var isUnlocked: Bool = Entitlement.isUnlocked
    /// The unlock was bought by someone else in the user's family group.
    @Published public private(set) var sharedByFamily = false
    @Published public private(set) var isLoading = false
    @Published public var lastError: String?
    /// When a tester started "testing as a new customer"; nil when not.
    @Published public private(set) var newCustomerSince: Date? = PurchaseManager.storedNewCustomerSince

    private var updateListenerTask: Task<Void, Never>?

    public init() {
        updateListenerTask = listenForTransactionUpdates()
        Task { await loadProduct() }
        Task { await refreshEntitlement() }
        Task { await unlockForBeta() }
    }

    deinit { updateListenerTask?.cancel() }

    public func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.productID, Self.trialProductID])
            product = products.first { $0.id == Self.productID }
            trialProduct = products.first { $0.id == Self.trialProductID }
        } catch {
            lastError = AppText.t("buy.error.load", ["error": error.localizedDescription])
        }
    }

    public func purchase() async {
        guard let product else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await unlock()
                await transaction.finish()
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

    /// The keyboard types: bought, or inside the free trial.
    public var canType: Bool { Entitlement.canType(unlocked: isUnlocked, trialEnds: trialEnds) }
    /// A trial was started once (running or over).
    public var trialUsed: Bool { trialEnds != nil }

    /// Starts the free trial by "buying" the free trial item.
    public func startTrial() async {
        guard let trialProduct else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await trialProduct.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                // A tester who already had the trial "buys" it again; Apple
                // returns the old purchase, so the test trial starts now.
                var start = transaction.purchaseDate
                if let since = newCustomerSince, start < since { start = Date() }
                setTrial(startedAt: start)
                await transaction.finish()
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

    /// Records the trial's end where the keyboard reads it. Apple's date,
    /// not the phone's, is the start, so reinstalling cannot restart it.
    private func setTrial(startedAt start: Date) {
        let end = Entitlement.trialEnd(startingAt: start)
        Entitlement.trialEnds = end
        trialEnds = end
    }

    public func restore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            // Restoring counts every purchase, also in a new-customer test:
            // that is what a customer with an earlier purchase would see.
            await refreshEntitlement(countingAll: true)
            await unlockForBeta()
            if !isUnlocked { lastError = AppText.t("buy.error.notfound") }
        } catch {
            lastError = AppText.t("buy.error.restore", ["error": error.localizedDescription])
        }
    }

    /// Re-derives unlock state from StoreKit's current entitlements — the
    /// source of truth is Apple's, the App Group flag is just a fast local
    /// mirror the extension can read without StoreKit or network access.
    public func refreshEntitlement(countingAll: Bool = false) async {
        for await result in Transaction.currentEntitlements {
            guard let transaction = try? checkVerified(result) else { continue }
            guard countingAll || countsInTest(transaction.purchaseDate) else { continue }
            if transaction.productID == Self.trialProductID {
                setTrial(startedAt: transaction.purchaseDate)
            } else if transaction.productID == Self.productID {
                sharedByFamily = transaction.ownershipType == .familyShared
                await unlock()
            }
        }
    }

    /// TestFlight testers get the keyboard unlocked: the beta has no price
    /// yet, and a tester should test the keyboard, not the purchase. Only a
    /// TestFlight install reports the sandbox environment (App Store installs
    /// say production, builds from Xcode say xcode), so this never unlocks a
    /// released copy.
    public func unlockForBeta() async {
        guard !isUnlocked, newCustomerSince == nil else { return }
        if Self.isTestFlightInstall { return await unlock() }
        // The App Store's own record, when the receipt file says nothing.
        if case .verified(let t) = try? await AppTransaction.shared, t.environment == .sandbox {
            await unlock()
        }
    }

    /// A TestFlight install carries a sandbox receipt; an App Store one a
    /// normal receipt; a build from Xcode none. Read locally, with no network
    /// — the first beta asked the App Store instead, and a tester behind a VPN
    /// was shown the purchase screen.
    public nonisolated static var isTestFlightInstall: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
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

    public var isTestingAsNewCustomer: Bool { newCustomerSince != nil }

    /// Locks the keyboard and forgets the trial, as for a new customer.
    /// Purchases made before this moment are ignored until the test stops,
    /// so a tester can go through the trial and the purchase again.
    public func startTestingAsNewCustomer() {
        guard Self.testingAllowed else { return }
        let now = Date()
        UserDefaults(suiteName: Entitlement.appGroupID)?.set(now, forKey: Self.newCustomerKey)
        newCustomerSince = now
        Entitlement.isUnlocked = false
        isUnlocked = false
        sharedByFamily = false
        Entitlement.trialEnds = nil
        trialEnds = nil
        lastError = nil
    }

    /// Back to the tester unlock.
    public func stopTestingAsNewCustomer() async {
        UserDefaults(suiteName: Entitlement.appGroupID)?.removeObject(forKey: Self.newCustomerKey)
        newCustomerSince = nil
        Entitlement.trialEnds = nil
        trialEnds = nil
        lastError = nil
        await refreshEntitlement()
        await unlockForBeta()
    }

    /// Ends a test trial at once, to see the keyboard lock.
    public func endTrialForTesting() {
        guard isTestingAsNewCustomer, trialEnds != nil else { return }
        let past = Date().addingTimeInterval(-60)
        Entitlement.trialEnds = past
        trialEnds = past
    }

    /// Outside a test every purchase counts; in one, only those made since.
    fileprivate func countsInTest(_ date: Date) -> Bool {
        newCustomerSince.map { date >= $0 } ?? true
    }

    #if DEBUG
    /// Development only — compiled out of Release builds. Writes the same
    /// shared flag a real purchase would, so the app -> App Group -> keyboard
    /// extension path can be tested on a device before the product exists in
    /// App Store Connect.
    public func debugSetUnlocked(_ value: Bool) {
        Entitlement.isUnlocked = value
        isUnlocked = value
    }

    /// Development only: forget the trial (nil), or start / end one by date.
    public func debugSetTrialEnds(_ date: Date?) {
        Entitlement.trialEnds = date
        trialEnds = date
    }
    #endif

    private func unlock() async {
        Entitlement.isUnlocked = true
        isUnlocked = true
    }

    private func setShared(_ shared: Bool) { sharedByFamily = shared }

    /// Apple withdrew the unlock: a refund, or — with Family Sharing — the
    /// buyer left the family group or stopped sharing.
    private func lock() async {
        Entitlement.isUnlocked = false
        isUnlocked = false
        sharedByFamily = false
    }

    private func listenForTransactionUpdates() -> Task<Void, Never> {
        Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let transaction = try? await self?.checkVerified(result) else { continue }
                let counts = await self?.countsInTest(transaction.purchaseDate) ?? true
                if transaction.productID == Self.trialProductID, !counts {
                    // An old test purchase, ignored while testing as a new customer.
                } else if transaction.productID == Self.trialProductID {
                    await self?.setTrial(startedAt: transaction.purchaseDate)
                } else if transaction.productID == Self.productID {
                    if transaction.revocationDate != nil {
                        await self?.lock()
                    } else if counts {
                        await self?.setShared(transaction.ownershipType == .familyShared)
                        await self?.unlock()
                    }
                }
                await transaction.finish()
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
