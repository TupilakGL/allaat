import SwiftUI
import AppKit

@main
struct Launcher {
    static func main() async {
        if CommandLine.arguments.contains("--selftest") { await selfTest(); return }
        ExplorerApp.main()
    }
}

/// Headless check of everything the window uses: lexicon, engine, analyser.
func selfTest() async {
    let (stems, missing) = Lexicon.load()
    print("stems: \(stems.count)  missing: \(missing)")
    do {
        let engine = try Engine()
        let an = try Flookup(inverse: false), gen = try Flookup(inverse: true)
        print("analyses(illu): \(an.lookup("illu"))")
        for probe in ["illu+N+Abs+Sg", "illu+N+Abs+Pl", "illu+N+Lok+Sg", "illu+N+Abs+Sg+3SgPoss", "oqar+V+Ind+3Sg", "oqar+NNGIT+vv+V+Ind+3Sg"] {
            for form in gen.lookup(probe) {
                let i = await engine.info(form)
                print("  \(probe) → \(form)  cost \(i.cost.map(String.init) ?? "-")  suggested after \(i.suggestedAfter.map(String.init) ?? "never")/\(i.length)  saves \(i.savedPercent.map { "\($0)%" } ?? "-")  \(i.emoji ?? "")")
            }
        }
        print("trace(nuannaarpunga): " + (await engine.trace("nuannaarpunga")).map { "\($0.prefix)=\($0.rank.map(String.init) ?? "·")" }.joined(separator: " "))
        print("corrections(angisuuvok): \(await engine.corrections("angisuuvok"))")
        print("completions(illoqar): \((await engine.completions("illoqar", limit: 5)).map { "\($0.rank). \($0.word) (\($0.cost ?? -1))" })")
    } catch { print("ERROR \(error)") }
}

struct ExplorerApp: App {
    @StateObject private var model = Model()
    init() { NSApplication.shared.setActivationPolicy(.regular) }   // when run with `swift run`
    var body: some Scene {
        WindowGroup("Kukkuniiaat Explorer") {
            RootView().environmentObject(model)
                .frame(minWidth: 1000, minHeight: 640)
                .task { NSApplication.shared.activate(ignoringOtherApps: true) }
        }
    }
}

/// Shared state: the lexicon, the keyboard's engine, and the analyser.
@MainActor
final class Model: ObservableObject {
    @Published var stems: [Stem] = []
    @Published var missing: [String] = []
    @Published var loading = true
    @Published var error: String?
    var engine: Engine?
    var analyse: Flookup?
    var generate: Flookup?

    init() {
        Task {
            let (s, m) = await Task.detached { Lexicon.load() }.value
            stems = s; missing = m
            do {
                engine = try Engine()
                analyse = try Flookup(inverse: false)
                generate = try Flookup(inverse: true)
            } catch { self.error = "\(error)" }
            loading = false
        }
    }

    func count(_ pos: PartOfSpeech) -> Int { stems.lazy.filter { $0.pos == pos }.count }

    /// Analyses of a surface word (analysis direction), off the main thread.
    func analyses(of word: String) async -> [String] {
        guard let a = analyse else { return [] }
        return await Task.detached { a.lookup(word) }.value
    }
    /// Surface forms for an analysis string (generation direction).
    func forms(for analysis: String) async -> [String] {
        guard let g = generate else { return [] }
        return await Task.detached { g.lookup(analysis) }.value
    }
}

enum Pane: Hashable {
    case stems(PartOfSpeech?)
    case word, prefix, overview
}

struct RootView: View {
    @EnvironmentObject var model: Model
    @State private var section: Pane? = .stems(nil)

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Section("Lexicon") {
                    Label("All stems", systemImage: "books.vertical").tag(Pane.stems(nil))
                    ForEach(PartOfSpeech.allCases) { p in
                        Label(p.rawValue, systemImage: p.symbol).tag(Pane.stems(p))
                    }
                }
                Section("Tools") {
                    Label("Word inspector", systemImage: "magnifyingglass").tag(Pane.word)
                    Label("Prefix explorer", systemImage: "text.cursor").tag(Pane.prefix)
                    Label("Overview", systemImage: "chart.bar").tag(Pane.overview)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            if model.loading {
                ProgressView("Loading the lexicon and the analyser…")
            } else if let e = model.error {
                ContentUnavailableView("Could not start", systemImage: "exclamationmark.triangle", description: Text(e))
            } else {
                switch section ?? .stems(nil) {
                case .stems(let p): StemsView(filter: p).id(p)
                case .word: WordView()
                case .prefix: PrefixView()
                case .overview: OverviewView()
                }
            }
        }
    }
}
