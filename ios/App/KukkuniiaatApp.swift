import SwiftUI
import Entitlement

@main
struct KukkuniiaatApp: App {
    @StateObject private var purchases = PurchaseManager()
    // Kalaallisut by default; the home screen switch can pick English.
    // Every screen is rebuilt when it changes, so all texts follow at once.
    @AppStorage(AppText.languageKey, store: UserDefaults(suiteName: Entitlement.appGroupID))
    private var language = "kl"

    /// `-showKeyboardPreview` opens the keyboard straight away, bypassing the
    /// paywall. This is a developer/test entry point only (used to drive the
    /// keyboard from the command line and the simulator during development);
    /// it does not affect the real enforcement point, which is the entitlement
    /// check inside the keyboard extension itself.
    private var previewOnLaunch: Bool {
        CommandLine.arguments.contains("-showKeyboardPreview")
    }

    init() {
        // the keyboard keeps tester readouts only where they can be seen
        let testers = ContentView.showsTesterTools
        if KeyboardDiagnostics.enabled && !testers { KeyboardDiagnostics.clearReadouts() }
        KeyboardDiagnostics.enabled = testers
    }

    var body: some Scene {
        WindowGroup {
            Group {
            if previewOnLaunch {
                KeyboardPreview().ignoresSafeArea(.keyboard)
            } else if purchases.canType {
                ContentView().environmentObject(purchases)
            } else {
                PaywallView(purchases: purchases)
            }
            }
            .id(language)
        }
    }
}
