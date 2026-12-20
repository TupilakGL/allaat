import Foundation

/// Where the project's data lives: the repo's build/ folder, found from this
/// source file's location (the app is a developer tool built in the repo).
enum Paths {
    static let repo: URL = {
        var u = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { u.deleteLastPathComponent() }      // …/tools/Explorer/Sources/KukkuniiaatExplorer/Data.swift
        return u
    }()
    static let build = repo.appendingPathComponent("build")
    static let dfa = build.appendingPathComponent("kal.dfa")
    static let frq = build.appendingPathComponent("kal.frq")
    static let bg = build.appendingPathComponent("kal.bg")
    static let foma = build.appendingPathComponent("kal.foma")
    static let flookup = build.appendingPathComponent("foma-src/foma/flookup")
}

enum PartOfSpeech: String, CaseIterable, Identifiable, Sendable {
    case noun = "Nouns", verb = "Verbs", name = "Names", other = "Other"
    var id: String { rawValue }
    var file: String {
        switch self { case .noun: "stems_n.txt"; case .verb: "stems_v.txt"; case .name: "stems_prop.txt"; case .other: "stems_other.txt" }
    }
    var symbol: String {
        switch self { case .noun: "cube"; case .verb: "figure.walk"; case .name: "mappin.and.ellipse"; case .other: "ellipsis.circle" }
    }
}

struct Stem: Identifiable, Hashable, Sendable {
    let id: Int
    let lemma: String
    let pos: PartOfSpeech
    /// Nouns listed with a capital are place and person names (+N+Prop).
    var isName: Bool { pos == .name || lemma.first?.isUppercase == true }
}

/// The analyser's lexicon, as exported by tools/lemmas.foma.
enum Lexicon {
    static func load() -> (stems: [Stem], missing: [String]) {
        var out: [Stem] = [], missing: [String] = []
        for pos in PartOfSpeech.allCases {
            let url = Paths.build.appendingPathComponent(pos.file)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { missing.append(pos.file); continue }
            for line in text.split(separator: "\n") where !line.isEmpty {
                out.append(Stem(id: out.count, lemma: String(line), pos: pos))
            }
        }
        out.sort { $0.lemma.localizedCaseInsensitiveCompare($1.lemma) == .orderedAscending }
        return (out.enumerated().map { Stem(id: $0.offset, lemma: $0.element.lemma, pos: $0.element.pos) }, missing)
    }
}
