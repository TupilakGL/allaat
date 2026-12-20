import SwiftUI

/// The lexicon list, and the selected stem's forms with everything the
/// keyboard does with them.
struct StemsView: View {
    @EnvironmentObject var model: Model
    let filter: PartOfSpeech?
    @State private var query = ""
    @State private var selection: Stem.ID?

    private var shown: [Stem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return model.stems.filter { s in
            (filter == nil || s.pos == filter) && (q.isEmpty || s.lemma.lowercased().hasPrefix(q))
        }
    }

    var body: some View {
        let list = shown
        HSplitView {
            VStack(spacing: 0) {
                TextField("Search stems (beginning)…", text: $query)
                    .textFieldStyle(.roundedBorder).padding(8)
                Text("\(list.count.formatted()) stems").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.bottom, 4)
                List(list, selection: $selection) { s in
                    HStack {
                        Text(s.lemma)
                        Spacer()
                        Text(s.isName ? "name" : s.pos.rawValue.dropLast().lowercased())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minWidth: 240, idealWidth: 280, maxWidth: 380)
            Group {
                if let id = selection, let s = model.stems.first(where: { $0.id == id }) {
                    LemmaDetail(stem: s).id(s.id)
                } else {
                    ContentUnavailableView("Pick a stem", systemImage: "character.book.closed",
                                           description: Text("Its forms, analyses, ranking cost and when the keyboard suggests each one."))
                }
            }
            .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(filter?.rawValue ?? "All stems")
    }
}

/// One generated form of a stem.
struct FormRow: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let analysis: String
    let info: FormInfo
}

struct LemmaDetail: View {
    @EnvironmentObject var model: Model
    let stem: Stem
    @State private var rows: [FormRow] = []
    @State private var citation: [String] = []
    @State private var busy = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(stem.lemma).font(.largeTitle.weight(.semibold)).textSelection(.enabled)
                Text(stem.isName ? "name" : stem.pos.rawValue.dropLast().lowercased())
                    .foregroundStyle(.secondary)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            if !citation.isEmpty {
                Text("Analyses of “\(stem.lemma)”: " + citation.joined(separator: " · "))
                    .font(.callout.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if !rows.isEmpty { summary }
            Table(rows) {
                TableColumn("Form") { r in
                    Text(r.info.word).fontWeight(r.info.cost == 0 ? .semibold : .regular).textSelection(.enabled)
                }.width(min: 120, ideal: 170)
                TableColumn("Meaning") { r in Text(r.label).foregroundStyle(.secondary) }.width(min: 80, ideal: 120)
                TableColumn("Analysis") { r in Text(r.analysis).font(.caption.monospaced()).textSelection(.enabled) }
                    .width(min: 160, ideal: 260)
                TableColumn("Cost") { r in Text(MorphCost.show(r.info.cost)).monospacedDigit() }.width(40)
                TableColumn("Suggested after") { r in
                    if let k = r.info.suggestedAfter { Text("\(k) of \(r.info.length) letters").monospacedDigit() }
                    else { Text("typed in full").foregroundStyle(.secondary) }
                }.width(min: 110, ideal: 130)
                TableColumn("Saves") { r in Text(r.info.savedPercent.map { "\($0) %" } ?? "–").monospacedDigit() }.width(50)
                TableColumn("Emoji") { r in Text(r.info.emoji ?? "") }.width(40)
            }
            Text("Cost: how the word is built (0 = plain stem form; inflections and derivations add to it) — the keyboard ranks cheaper words first. Suggested after: letters typed before the keyboard offers the word among its three suggestions; Saves: the share of its letters you skip by tapping it.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .task { await load() }
    }

    private var summary: some View {
        let predicted = rows.filter { $0.info.suggestedAfter != nil }
        let saved = predicted.compactMap(\.info.savedPercent)
        let avg = saved.isEmpty ? 0 : saved.reduce(0, +) / saved.count
        return HStack(spacing: 24) {
            stat("\(rows.count)", "forms shown")
            stat("\(predicted.count) of \(rows.count)", "suggested before typed in full")
            stat("\(avg) %", "average letters saved")
            stat(MorphCost.show(rows.compactMap(\.info.cost).min()), "lowest cost")
        }
    }
    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading) { Text(v).font(.title3.weight(.semibold)).monospacedDigit(); Text(l).font(.caption).foregroundStyle(.secondary) }
    }

    /// Paradigm probes per part of speech; only forms the analyser generates are shown.
    private var probes: [(String, String)] {
        let l = stem.lemma
        switch stem.pos {
        case .verb:
            return [("I","+V+Ind+1Sg"),("you","+V+Ind+2Sg"),("he / she","+V+Ind+3Sg"),("we","+V+Ind+1Pl"),
                    ("you (pl)","+V+Ind+2Pl"),("they","+V+Ind+3Pl"),("does he?","+V+Int+3Sg"),("do it!","+V+Imp+2Sg"),
                    ("one who…","+V+Par+3Sg"),("because he…","+V+Cau+3Sg"),("if he…","+V+Con+3Sg"),
                    ("he doesn't","+NNGIT+vv+V+Ind+3Sg"),("he → it","+V+Ind+3Sg+3SgO"),("I → you","+V+Ind+1Sg+2SgO"),
                    ("I → it","+V+Ind+1Sg+3SgO"),("they → it","+V+Ind+3Pl+3SgO")].map { ($0.0, l + $0.1) }
        case .noun, .name:
            let base = stem.isName && stem.pos == .noun ? "+N+Prop" : (stem.pos == .name ? "+Prop" : "+N")
            return [("one","+Abs+Sg"),("many","+Abs+Pl"),("of (Rel)","+Rel+Sg"),("of many","+Rel+Pl"),("in / at","+Lok+Sg"),
                    ("in many","+Lok+Pl"),("to","+Trm+Sg"),("from","+Abl+Sg"),("with / by","+Ins+Sg"),("through","+Via+Sg"),
                    ("like","+Aeq+Sg"),("my","+Abs+Sg+1SgPoss"),("your","+Abs+Sg+2SgPoss"),("his / her","+Abs+Sg+3SgPoss"),
                    ("their","+Abs+Sg+3PlPoss"),("his / her (pl)","+Abs+Pl+3SgPoss")].map { ($0.0, l + base + $0.1) }
        case .other:
            return [("","+Interj"),("","+Adv"),("","+part"),("","+Conj"),("","+Pron+Abs+Sg"),("","+Num+Abs+Sg")].map { ($0.0, l + $0.1) }
        }
    }

    private func load() async {
        busy = true
        citation = await model.analyses(of: stem.lemma)
        guard let engine = model.engine else { busy = false; return }
        var out: [FormRow] = []
        for (label, analysis) in probes {
            for form in await model.forms(for: analysis) {
                let info = await engine.info(form)
                out.append(FormRow(label: label, analysis: analysis, info: info))
                if Task.isCancelled { return }
            }
            rows = out
        }
        rows = out
        busy = false
    }
}
