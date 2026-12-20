import SwiftUI

/// Any word: its analyses, cost, and the keyboard's suggestions at every letter.
struct WordView: View {
    @EnvironmentObject var model: Model
    @State private var word = "illoqarfik"
    @State private var analyses: [String] = []
    @State private var info: FormInfo?
    @State private var trace: [TraceStep] = []
    @State private var fixes: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("A Greenlandic word", text: $word).textFieldStyle(.roundedBorder).font(.title2)
                .onSubmit { Task { await run() } }
            if let info {
                HStack(spacing: 24) {
                    badge(info.accepted ? "Real word" : "Not a word", info.accepted ? .green : .orange)
                    Text("Cost \(MorphCost.show(info.cost))").monospacedDigit()
                    if let k = info.suggestedAfter { Text("Suggested after \(k) of \(info.length) letters · saves \(info.savedPercent ?? 0) %") }
                    else if info.accepted { Text("Not suggested before typed in full").foregroundStyle(.secondary) }
                    if let e = info.emoji { Text("Emoji \(e)") }
                }
            }
            if !analyses.isEmpty {
                GroupBox("Analyses (\(analyses.count))") {
                    ScrollView { VStack(alignment: .leading, spacing: 4) {
                        ForEach(analyses, id: \.self) { a in
                            HStack { Text(a).font(.callout.monospaced()).textSelection(.enabled); Spacer()
                                     Text("cost \(MorphCost.show(MorphCost.of(a)))").font(.caption).foregroundStyle(.secondary) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 140)
                }
            }
            if !fixes.isEmpty {
                GroupBox("Spelling suggestions") { Text(fixes.joined(separator: "   ")).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading) }
            }
            if !trace.isEmpty {
                Text("What the suggestion strip shows at each letter").font(.headline)
                Table(trace) {
                    TableColumn("Typed") { t in Text(t.prefix).font(.body.monospaced()) }.width(min: 90, ideal: 140)
                    TableColumn("Suggestions") { t in
                        HStack(spacing: 14) { ForEach(t.suggestions, id: \.self) { s in
                            Text(s).fontWeight(s == word ? .bold : .regular).foregroundStyle(s == word ? Color.accentColor : .primary)
                        } }
                    }
                    TableColumn("Word shown?") { t in Text(t.rank.map { "yes, #\($0)" } ?? "") }.width(90)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .navigationTitle("Word inspector")
        .task { await run() }
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.callout.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.opacity(0.18), in: Capsule()).foregroundStyle(c)
    }

    private func run() async {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty, let engine = model.engine else { return }
        analyses = await model.analyses(of: w)
        info = await engine.info(w)
        trace = await engine.trace(w)
        fixes = info?.accepted == true ? [] : await engine.corrections(w)
    }
}

/// A beginning: the keyboard's ranked completions, far past the three shown.
struct PrefixView: View {
    @EnvironmentObject var model: Model
    @State private var prefix = "illoqar"
    @State private var items: [Completion] = []
    @State private var fixes: [String] = []
    @State private var limit = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Beginning of a word", text: $prefix).textFieldStyle(.roundedBorder).font(.title2)
                    .onChange(of: prefix) { Task { await run() } }
                Stepper("\(limit) results", value: $limit, in: 10...60, step: 10)
                    .onChange(of: limit) { Task { await run() } }
            }
            if items.isEmpty && !fixes.isEmpty {
                Text("No word starts like this. Spelling suggestions: " + fixes.joined(separator: ", "))
                    .foregroundStyle(.orange)
            }
            Table(items) {
                TableColumn("#") { c in Text("\(c.rank)").monospacedDigit().foregroundStyle(c.rank <= 3 ? .primary : .secondary) }
                    .width(30)
                TableColumn("Completion") { c in Text(c.word).fontWeight(c.rank <= 3 ? .semibold : .regular).textSelection(.enabled) }
                TableColumn("Cost") { c in Text(MorphCost.show(c.cost)).monospacedDigit() }.width(50)
                TableColumn("Emoji") { c in Text(c.emoji ?? "") }.width(50)
            }
            Text("The first three (bold) are what the keyboard's suggestion strip shows. Case-folded matches (sentence starts, names) are included as on the keyboard; your personal learning is not.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .navigationTitle("Prefix explorer")
        .task { await run() }
    }

    private func run() async {
        let p = prefix.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, let engine = model.engine else { items = []; fixes = []; return }
        items = await engine.completions(p, limit: limit)
        fixes = items.isEmpty ? await engine.corrections(p) : []
    }
}

struct OverviewView: View {
    @EnvironmentObject var model: Model
    @State private var states = 0
    var body: some View {
        Form {
            Section("Lexicon (stems in the analyser)") {
                ForEach(PartOfSpeech.allCases) { p in LabeledContent(p.rawValue, value: model.count(p).formatted()) }
                LabeledContent("Total", value: model.stems.count.formatted())
                if !model.missing.isEmpty {
                    Text("Missing: \(model.missing.joined(separator: ", ")) — run tools/lemmas.foma in build/.")
                        .foregroundStyle(.orange)
                }
            }
            Section("Keyboard data") {
                LabeledContent("Automaton", value: "\(states.formatted()) states")
                LabeledContent("File", value: Paths.dfa.path)
                LabeledContent("Analyser", value: Paths.foma.path)
            }
            Section("How ranking works") {
                Text("Every analysis symbol has a cost (tools/morphcost.h): stems, parts of speech and the plain forms cost 0, inflections 1–4 (possessives and questions 1.5), each derivation or clitic 2. A word costs as much as its cheapest analysis. The keyboard ranks completions by cost weighed against length (one unit of cost ≈ 5/3 of a letter), names reached by capitalisation last; your own learned words come first on the phone.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Overview")
        .task { states = await model.engine?.states ?? 0 }
    }
}
