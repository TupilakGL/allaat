import SwiftUI
import Entitlement

struct PaywallView: View {
    @ObservedObject var purchases: PurchaseManager
    var onUnlocked: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    // The app's language; the whole app is rebuilt when it changes (see KukkuniiaatApp).
    @AppStorage(AppText.languageKey, store: UserDefaults(suiteName: Entitlement.appGroupID))
    private var language = "kl"

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // The first screen a new user sees, so the language can be
                // changed here too. Written in both languages, like on the home screen.
                Picker("Oqaatsit · Language", selection: $language) {
                    Text("Kalaallisut").tag("kl")
                    Text("English").tag("en")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Oqaatsit · Language")
                .frame(maxWidth: 320)
                .padding(.horizontal)
                .padding(.top, 12)

                Image(systemName: "keyboard.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)

                Text("Allaat")
                    .font(.largeTitle.weight(.bold))

                Text(T("buy.intro"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                VStack(alignment: .leading, spacing: 12) {
                    featureRow("checkmark.circle.fill", T("buy.feature1"))
                    featureRow("checkmark.circle.fill", T("buy.feature2"))
                    featureRow("checkmark.circle.fill", T("buy.feature3"))
                    featureRow("checkmark.circle.fill", T("buy.feature4"))
                }
                .padding()
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)

                if purchases.trialEnded {
                    Text(T("buy.trial.ended"))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                // One subscription; the free trial is its introductory offer.
                // Its terms are shown before buying (App Review 3.1.2): name,
                // length, price per month, automatic renewal, how to cancel.
                if let product = purchases.product {
                    VStack(spacing: 10) {
                        Button {
                            Task {
                                await purchases.subscribe()
                                if purchases.canType { onUnlocked?(); dismiss() }
                            }
                        } label: {
                            HStack {
                                if purchases.isLoading {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(purchases.isEligibleForTrial
                                         ? T("buy.trial.start")
                                         : T("buy.subscribe", ["price": product.displayPrice]))
                                        .font(.headline)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.tint, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                        }
                        .disabled(purchases.isLoading)
                        .accessibilityHint(product.displayName)
                        Text(T(purchases.isEligibleForTrial ? "buy.trial.terms" : "buy.sub.terms",
                               ["price": product.displayPrice]))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)
                } else {
                    ProgressView(T("buy.loading"))
                        .padding()
                }

                Button(T("buy.restore")) {
                    Task {
                        await purchases.restore()
                        if purchases.canType { onUnlocked?(); dismiss() }
                    }
                }
                .font(.footnote)
                .disabled(purchases.isLoading)

                HStack(spacing: 20) {
                    Link(T("buy.terms"), destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link(T("buy.privacy"), destination: URL(string: "https://allaat.com/privacy/")!)
                }
                .font(.footnote)

                #if DEBUG
                VStack(spacing: 6) {
                    Text("DEBUG BUILD ONLY")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                    Button("Simulate trial start (7 days)") {
                        purchases.debugSetSubscription(until: Entitlement.trialEnd(startingAt: Date()), trial: true)
                        onUnlocked?()
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    Button("Simulate tester unlock") {
                        purchases.debugSetUnlocked(true)
                        onUnlocked?()
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
                .padding(.top, 4)
                #endif

                if let error = purchases.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                if purchases.isTestingAsNewCustomer {
                    VStack(spacing: 6) {
                        Text(T("testers.newcustomer.on"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Button(T("testers.newcustomer.stop")) {
                            Task { await purchases.stopTestingAsNewCustomer() }
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                    }
                    .padding(.top, 4)
                }

                Text(T("buy.credits"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.bottom, 24)
            }
        }
    }

    private func featureRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.tint)
            Text(text).font(.subheadline)
            Spacer(minLength: 0)
        }
    }
}

#Preview { PaywallView(purchases: PurchaseManager()) }
