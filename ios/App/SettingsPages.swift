import SwiftUI
import Entitlement
import KeyboardUI

/// A switch with a one-line explanation under its title.
struct SettingToggle: View {
    let title: String, detail: String, icon: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: icon)
            }
        }
    }
}

private var appliesNextTime: String { T("typing.applies") }

// MARK: - Typing

struct TypingSettings: View {
    @State private var swipe = KeyboardSettings.swipeTyping
    @State private var slips = KeyboardSettings.forgiveSlips
    @State private var places = KeyboardSettings.placeNames
    @State private var numberRow = KeyboardSettings.numberRow
    @State private var clipboard = KeyboardSettings.clipboardKeyEnabled
    @State private var clipboardMinutes = KeyboardSettings.clipboardMinutes
    @State private var aiRanking = KeyboardSettings.aiRanking

    var body: some View {
        List {
            Section {
                SettingToggle(title: T("typing.swipe"),
                              detail: T("typing.swipe.detail"),
                              icon: "hand.draw", isOn: $swipe)
                    .onChange(of: swipe) { _, on in KeyboardSettings.swipeTyping = on }
                SettingToggle(title: T("typing.slips"),
                              detail: T("typing.slips.detail"),
                              icon: "hand.point.up.left", isOn: $slips)
                    .onChange(of: slips) { _, on in KeyboardSettings.forgiveSlips = on }
                SettingToggle(title: T("typing.places"),
                              detail: T("typing.places.detail"),
                              icon: "mappin.and.ellipse", isOn: $places)
                    .onChange(of: places) { _, on in KeyboardSettings.placeNames = on }
                SettingToggle(title: T("typing.numberrow"),
                              detail: T("typing.numberrow.detail"),
                              icon: "textformat.123", isOn: $numberRow)
                    .onChange(of: numberRow) { _, on in KeyboardSettings.numberRow = on }
                SettingToggle(title: T("typing.clipboard"),
                              detail: T("typing.clipboard.detail"),
                              icon: "clipboard", isOn: $clipboard)
                    .onChange(of: clipboard) { _, on in KeyboardSettings.clipboardKeyEnabled = on }
                if clipboard {
                    Picker(selection: $clipboardMinutes) {
                        Text(T("typing.clipboard.1min")).tag(1)
                        Text(T("typing.clipboard.3min")).tag(3)
                    } label: {
                        Label(T("typing.clipboard.after"), systemImage: "timer")
                    }
                    .onChange(of: clipboardMinutes) { _, m in KeyboardSettings.clipboardMinutes = m }
                }
                SettingToggle(title: T("typing.ai"),
                              detail: T("typing.ai.detail"),
                              icon: "sparkles", isOn: $aiRanking)
                    .onChange(of: aiRanking) { _, on in KeyboardSettings.aiRanking = on }
            } footer: {
                Text(appliesNextTime)
            }
        }
        .navigationTitle(T("typing.title"))
    }
}

// MARK: - Look & sound

struct LookAndSoundSettings: View {
    @State private var theme = KeyboardSettings.theme
    @State private var click = KeyClick.from(KeyboardSettings.clickSound).rawValue
    @State private var haptics = KeyboardSettings.hapticsEnabled
    @State private var nationalDay = KeyboardSettings.nationalDayFlag

    // texts: look.theme.<tag>(.detail), look.sound.<tag>(.detail)
    private let themes: [(tag: String, hasNote: Bool)] = [
        ("ios", true), ("iosglass", true), ("glass", false), ("flat", false),
        ("keycaps", false), ("deepkeycaps", false), ("classic", false), ("glow", true), ("erfalasorput", true),
    ]
    private let sounds = ["system", "new", "soft", "off"]

    var body: some View {
        List {
            Section {
                ForEach(themes, id: \.tag) { t in
                    choice(T("look.theme." + t.tag), t.hasNote ? T("look.theme.\(t.tag).detail") : nil,
                           selected: theme == t.tag) {
                        theme = t.tag; KeyboardSettings.theme = t.tag
                    }
                }
            } header: {
                Text(T("look.theme"))
            } footer: {
                Text(T("look.theme.note"))
            }

            Section {
                SettingToggle(title: T("look.nationalday"),
                              detail: T("look.nationalday.detail"),
                              icon: "flag", isOn: $nationalDay)
                    .onChange(of: nationalDay) { _, on in KeyboardSettings.nationalDayFlag = on }
            }

            Section {
                ForEach(sounds, id: \.self) { tag in
                    choice(T("look.sound." + tag), T("look.sound.\(tag).detail"), selected: click == tag) {
                        click = tag; KeyboardSettings.clickSound = tag
                        // a taste of it: two keys and a space
                        let k = KeyClick.from(tag)
                        k.preload()
                        k.play(.key)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { k.play(.key) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { k.play(.space) }
                    }
                }
            } header: {
                Text(T("look.sound"))
            } footer: {
                Text(T("look.sound.note"))
            }

            Section {
                SettingToggle(title: T("look.vibration"),
                              detail: T("look.vibration.detail"),
                              icon: "hand.tap", isOn: $haptics)
                    .onChange(of: haptics) { _, on in KeyboardSettings.hapticsEnabled = on }
            } footer: {
                Text(appliesNextTime)
            }
        }
        .navigationTitle(T("look.title"))
    }

    private func choice(_ name: String, _ note: String?, selected: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Color.primary)
                    if let note { Text(note).font(.footnote).foregroundStyle(Color.secondary) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
            .contentShape(Rectangle())
        }
    }
}

// MARK: - Learning

struct LearningSettings: View {
    @State private var learning = KeyboardSettings.learningEnabled
    @State private var confirmForget = false
    @State private var forgotten = false

    var body: some View {
        List {
            Section {
                SettingToggle(title: T("learning.toggle"),
                              detail: T("learning.toggle.detail"),
                              icon: "sparkles", isOn: $learning)
                    .onChange(of: learning) { _, on in KeyboardSettings.learningEnabled = on }
            } footer: {
                Text(T("learning.note"))
            }
            Section {
                Button(role: .destructive) { confirmForget = true } label: {
                    Label(forgotten ? T("learning.forgotten") : T("learning.forget"),
                          systemImage: "trash")
                }
                .disabled(forgotten)
                .confirmationDialog(T("learning.forget.confirm"),
                                    isPresented: $confirmForget, titleVisibility: .visible) {
                    Button(T("learning.forget"), role: .destructive) {
                        KeyboardSettings.requestLearningReset()
                        forgotten = true
                    }
                }
            } footer: {
                Text(T("learning.forget.note"))
            }
            Section(T("learning.never")) {
                Text(T("learning.never.detail"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(T("learning.title"))
    }
}

// MARK: - Privacy

struct PrivacyPage: View {
    var body: some View {
        List {
            Section {
                Label(T("privacy.1"),
                      systemImage: "network.slash")
                Label(T("privacy.2"),
                      systemImage: "iphone")
                Label(T("privacy.3"),
                      systemImage: "hand.tap")
                Label(T("privacy.4"),
                      systemImage: "clipboard")
            }
        }
        .navigationTitle(T("privacy.title"))
    }
}

// MARK: - About

struct AboutPage: View {
    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
    var body: some View {
        List {
            Section {
                Text(T("about.intro"))
                LabeledContent(T("about.version"), value: version)
            }
            Section(T("about.purchase")) {
                Text(T("about.purchase.detail"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(T("about.credits")) {
                Text(T("about.credits.morphology"))
                    .font(.footnote).foregroundStyle(.secondary)
                // markdown, for the OpenStreetMap link
                Text((try? AttributedString(markdown: T("about.credits.streets"))) ?? AttributedString(T("about.credits.streets")))
                Text(T("about.credits.ai"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(T("about.title"))
    }
}

// MARK: - For testers

struct TesterTools: View {
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var testText = ""
    @State private var testNumber = ""
    @State private var testDecimal = ""
    @State private var testPhone = ""
    @State private var fieldLog = KeyboardDiagnostics.fields
    @State private var touchLog = KeyboardDiagnostics.touches
    @State private var recognizers = KeyboardDiagnostics.recognizers

    var body: some View {
        List {
            Section {
                NavigationLink(T("testers.heightcheck")) { HeightCheck() }
            }

            if PurchaseManager.testingAllowed {
                Section {
                    if purchases.isTestingAsNewCustomer {
                        if purchases.isInTrial {
                            Button(T("testers.newcustomer.endtrial"), role: .destructive) {
                                purchases.endTrialForTesting()
                            }
                        }
                        Button(T("testers.newcustomer.stop")) {
                            Task { await purchases.stopTestingAsNewCustomer() }
                        }
                    } else {
                        Button(T("testers.newcustomer.start")) {
                            purchases.startTestingAsNewCustomer()
                        }
                    }
                } header: {
                    Text(T("testers.newcustomer"))
                } footer: {
                    Text(T("testers.newcustomer.note"))
                }
            }

            Section {
                TextField(T("testers.field.text"), text: $testText)
                TextField(T("testers.field.whole"), text: $testNumber).keyboardType(.numberPad)
                TextField(T("testers.field.amount"), text: $testDecimal).keyboardType(.decimalPad)
                TextField(T("testers.field.phone"), text: $testPhone).keyboardType(.phonePad)
            } header: {
                Text(T("testers.fields"))
            } footer: {
                Text(T("testers.fields.note"))
            }

            Section(T("testers.status")) {
                LabeledContent(T("testers.keyresponse")) {
                    if let t = KeyboardDiagnostics.timing {
                        Text(T("testers.keyresponse.value", ["avg": String(format: "%.1f", t.averageMs),
                                                             "worst": String(format: "%.0f", t.worstMs),
                                                             "count": "\(t.keys)"]))
                            .monospacedDigit()
                    } else {
                        Text(T("testers.notused")).foregroundStyle(.secondary)
                    }
                }
                LabeledContent(T("testers.fullaccess")) {
                    switch KeyboardDiagnostics.fullAccess {
                    case .some(true):  Text(T("testers.on")).foregroundStyle(.green)
                    case .some(false): Text(T("testers.off")).foregroundStyle(.orange)
                    case .none:        Text(T("testers.notused")).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                if fieldLog.isEmpty {
                    Text(T("testers.fieldcheck.none")).foregroundStyle(.secondary)
                }
                ForEach(fieldLog, id: \.self) { line in
                    Text(line).font(.caption.monospaced()).textSelection(.enabled)
                }
                Button(T("testers.refresh")) { fieldLog = KeyboardDiagnostics.fields }
                Button(T("testers.clear"), role: .destructive) {
                    KeyboardDiagnostics.clearFields(); fieldLog = []
                }
            } header: {
                Text(T("testers.fieldcheck"))
            } footer: {
                Text(T("testers.fieldcheck.note"))
            }

            Section {
                Button(T("testers.refresh")) {
                    touchLog = KeyboardDiagnostics.touches
                    recognizers = KeyboardDiagnostics.recognizers
                }
                if !recognizers.isEmpty {
                    DisclosureGroup(T("testers.touchcheck.gestures", ["count": "\(recognizers.count)"])) {
                        ForEach(recognizers, id: \.self) { Text($0).font(.caption2.monospaced()) }
                    }
                }
                if touchLog.isEmpty {
                    Text(T("testers.touchcheck.none")).foregroundStyle(.secondary)
                }
                Text(touchLog.suffix(40).joined(separator: "\n"))
                    .font(.caption2.monospaced()).textSelection(.enabled)
            } header: {
                Text(T("testers.touchcheck"))
            } footer: {
                Text(T("testers.touchcheck.note"))
            }

            #if DEBUG
            Section("DEBUG BUILD ONLY") {
                Button("Lock the keyboard again", role: .destructive) {
                    purchases.debugSetUnlocked(false)
                    purchases.debugSetSubscription(until: nil, trial: false)
                }
                Button("End the free trial now", role: .destructive) {
                    purchases.debugSetUnlocked(false)
                    purchases.debugSetSubscription(until: Date().addingTimeInterval(-60), trial: true)
                }
            }
            #endif
        }
        .navigationTitle(T("testers.title"))
    }
}

/// Each opening of the keyboard and the bar height it chose, to find out where
/// it guesses wrong on a real iPhone (see OpeningNotes).
struct HeightCheck: View {
    @Environment(\.scenePhase) private var phase
    @State private var openings = KeyboardDiagnostics.openings
    @State private var copied = false

    /// What the heights depend on: iOS, the size of the screen, the build.
    private var device: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion, size = UIScreen.main.bounds.size
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "iOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion) · \(Int(size.width)) × \(Int(size.height)) · build \(build)"
            + (KeyboardSettings.numberRow ? " · number row" : "")
    }

    var body: some View {
        List {
            Section {
                Text(T("testers.heightcheck.note")).font(.footnote).foregroundStyle(.secondary)
                Text(device).font(.footnote.monospaced())
            }
            Section {
                if openings.isEmpty {
                    Text(T("testers.heightcheck.none")).foregroundStyle(.secondary)
                }
                ForEach(openings, id: \.self) { entry in
                    let lines = entry.split(separator: "\n", maxSplits: 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lines.first ?? "").font(.footnote.monospaced().weight(.semibold))
                        Text(lines.dropFirst().first ?? "").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(T("testers.heightcheck"))
        .toolbar {
            Button(T("testers.heightcheck.copy"), systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = ([device] + openings).joined(separator: "\n\n")
                copied = true
            }
            .disabled(openings.isEmpty)
            Button(T("testers.clear"), systemImage: "trash") {
                KeyboardDiagnostics.clearOpenings(); openings = []
            }
            .disabled(openings.isEmpty)
        }
        .onAppear { openings = KeyboardDiagnostics.openings }
        .onChange(of: phase) { _, now in
            guard now == .active else { return }
            openings = KeyboardDiagnostics.openings
            copied = false
        }
    }
}
