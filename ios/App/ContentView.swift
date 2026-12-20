import SwiftUI
import StoreKit
import Entitlement
import KeyboardUI

/// The app's home screen: is the keyboard set up, try it, and the settings
/// grouped into a few plain pages. Tester tools live on their own page at
/// the bottom, out of the way.
struct ContentView: View {
    @EnvironmentObject private var purchases: PurchaseManager

    static var showsTesterTools: Bool {
        #if DEBUG
        return true
        #else
        return PurchaseManager.isTestFlightInstall
        #endif
    }

    private var trialText: String {
        let days = Entitlement.trialDaysLeft(trialEnds: purchases.trialEnds) ?? 0
        return days <= 1 ? T("home.trial.last") : T("home.trial", ["days": String(days)])
    }
    @Environment(\.scenePhase) private var phase
    @State private var showManage = false
    // Written by the keyboard itself the first time it appears in an app,
    // so "seen" means it has been added in Settings and used.
    @State private var seen = KeyboardDiagnostics.lastSeen != nil
    @State private var fullAccess = KeyboardDiagnostics.fullAccess
    // The app's language; the whole app is rebuilt when it changes (see KukkuniiaatApp).
    @AppStorage(AppText.languageKey, store: UserDefaults(suiteName: Entitlement.appGroupID))
    private var language = "kl"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(T("home.subtitle"))
                            .font(.title2.weight(.semibold))
                        Text(T("home.intro"))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                // Always written in both languages, so anyone can find it.
                Section("Oqaatsit · Language") {
                    Picker("Oqaatsit · Language", selection: $language) {
                        Text("Kalaallisut").tag("kl")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section(T("home.section.setup")) {
                    if seen {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(T("home.ready"))
                                Text(T("home.ready.detail"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        if fullAccess == false {
                            Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(T("home.fullaccess"))
                                        Text(T("home.fullaccess.detail"))
                                            .font(.footnote).foregroundStyle(Color.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                                }
                            }
                        }
                    } else {
                        SetupSteps()
                    }
                }

                Section(T("home.section.try")) {
                    NavigationLink {
                        KeyboardPreview()
                            .ignoresSafeArea(.keyboard)
                            .navigationTitle(T("home.try.title"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Row(T("home.try"), "keyboard", T("home.try.detail"))
                    }
                }

                Section(T("home.section.settings")) {
                    NavigationLink { TypingSettings() } label: {
                        Row(T("home.typing"), "hand.draw", T("home.typing.detail"))
                    }
                    NavigationLink { LookAndSoundSettings() } label: {
                        Row(T("home.look"), "paintpalette", T("home.look.detail"))
                    }
                    NavigationLink { LearningSettings() } label: {
                        Row(T("home.learning"), "sparkles", T("home.learning.detail"))
                    }
                }

                Section {
                    NavigationLink { PrivacyPage() } label: {
                        Row(T("home.privacy"), "lock.shield", T("home.privacy.detail"))
                    }
                    if purchases.isUnlocked {
                        // testers and development builds
                        Label(T("home.unlocked"), systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        // the free trial's days left, or the running
                        // subscription; both lead to Apple's page to manage
                        // or cancel it
                        Button { showManage = true } label: {
                            if purchases.isInTrial {
                                Row(trialText, "clock", T("home.trial.detail",
                                                          ["price": purchases.product?.displayPrice ?? ""]))
                            } else {
                                Row(T("home.subscribed"), "checkmark.seal.fill", T("home.manage"))
                            }
                        }
                        .manageSubscriptionsSheet(isPresented: $showManage)
                        // back from Apple's page: pick up a cancellation at once
                        .onChange(of: showManage) { _, open in
                            if !open { Task { await purchases.refresh() } }
                        }
                    }
                    if seen {
                        NavigationLink {
                            List { Section { SetupSteps() } }.navigationTitle(T("setup.title"))
                        } label: {
                            Row(T("home.howto"), "questionmark.circle", nil)
                        }
                    }
                    NavigationLink { AboutPage() } label: {
                        Row(T("home.about"), "info.circle", nil)
                    }
                }

                // developer and tester aids: TestFlight and Xcode builds only,
                // never in the App Store version
                if Self.showsTesterTools {
                    Section {
                        NavigationLink { TesterTools() } label: {
                            Row(T("home.testers"), "wrench.and.screwdriver", T("home.testers.detail"))
                        }
                    }
                }
            }
            .navigationTitle("Allaat")
            .onChange(of: phase) { _, now in
                // back from Settings: pick up a newly added keyboard / Full Access
                if now == .active {
                    seen = KeyboardDiagnostics.lastSeen != nil
                    fullAccess = KeyboardDiagnostics.fullAccess
                }
            }
        }
    }
}

/// The text for `key` in the app's language (Kalaallisut unless English is chosen).
func T(_ key: String, _ args: [String: String] = [:]) -> String { AppText.t(key, args) }

/// A settings row: icon, title and a short grey line saying what's inside.
struct Row: View {
    let title: String, icon: String, detail: String?
    init(_ title: String, _ icon: String, _ detail: String?) {
        self.title = title; self.icon = icon; self.detail = detail
    }
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: icon)
        }
    }
}

/// The four steps to add the keyboard, with a button straight to Settings.
struct SetupSteps: View {
    var body: some View {
        Label(T("setup.step1"), systemImage: "1.circle")
        Label(T("setup.step2"), systemImage: "2.circle")
        Label(T("setup.step3"), systemImage: "3.circle")
        Label(T("setup.step4"), systemImage: "4.circle")
        Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
            Label(T("setup.open"), systemImage: "arrow.up.forward.app")
                .font(.body.weight(.semibold))
        }
    }
}

#Preview { ContentView().environmentObject(PurchaseManager()) }
