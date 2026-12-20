import Foundation

/// Greenland's towns and settlements, offered while their name is being
/// typed — an optional extra (the app's "Place names" switch).
///
/// The analyser knows most of these, but ranks long names late: by how a
/// word is built, *Ittoqqortoormiit* came up only after 11 of its 16 letters.
/// This puts the name in the strip once three letters of it are typed.
/// Inflected forms (Nuummi, Sisimiunut) still come from the analyser only.
/// Narsarmijit, which the analyser lacks, is offered from here.
///
/// Towns first, then settlements, so that when several names share a
/// beginning the town is the one offered. Current Greenlandic spelling.
///
/// Street names too (StreetNameData.swift, from OpenStreetMap — see
/// tools/streets): a street is offered from four letters on, in the last
/// slot, since nearly any capitalised start matches one of them; and once
/// a street's first word is written, its next word comes in the middle slot
/// ("Imiilersuup ⎵" → "Aqqutaa", "Prs. ⎵" → "Benediktesvej").
public enum PlaceNames {
    public static let all: [String] = [
        // towns
        "Nuuk", "Sisimiut", "Ilulissat", "Qaqortoq", "Aasiaat", "Maniitsoq",
        "Tasiilaq", "Paamiut", "Narsaq", "Nanortalik", "Uummannaq", "Upernavik",
        "Qasigiannguit", "Qeqertarsuaq", "Qaanaaq", "Ittoqqortoormiit", "Kangaatsiaq",
        // settlements
        "Kangerlussuaq", "Narsarsuaq", "Aappilattoq", "Narsarmijit", "Tasiusaq",
        "Ammassivik", "Alluitsup Paa", "Eqalugaarsuit", "Saarloq", "Qassimiut",
        "Igaliku", "Qassiarsuk", "Arsuk", "Kapisillit", "Qeqertarsuatsiaat",
        "Atammik", "Napasoq", "Kangaamiut", "Sarfannguit", "Itilleq", "Attu",
        "Iginniarfik", "Ikerasaarsuk", "Niaqornaarsuk", "Kitsissuarsuit", "Akunnaaq",
        "Ikamiut", "Qeqertaq", "Saqqaq", "Oqaatsut", "Ilimanaq", "Saattut",
        "Ikerasak", "Ukkusissat", "Illorsuit", "Niaqornat", "Nuugaatsiaq", "Qaarsut",
        "Kangersuatsiaq", "Upernavik Kujalleq", "Nuussuaq", "Innaarsuit", "Naajaat",
        "Kullorsuaq", "Savissivik", "Siorapaluk", "Qeqertat", "Kuummiit", "Kulusuk",
        "Tiniteqilaaq", "Isortoq", "Sermiligaaq", "Ikerasassuaq",
    ]

    /// The first place name that `prefix` (three letters or more, starting
    /// with a capital — a name, or a sentence start) begins, and is not
    /// already the whole word typed.
    public static func match(_ prefix: String) -> String? {
        guard prefix.count >= 3, let first = prefix.first, first.isUppercase else { return nil }
        let p = prefix.lowercased()
        return all.first { $0.count > prefix.count && $0.lowercased().hasPrefix(p) }
    }

    /// The most used street whose name `prefix` (four letters or more,
    /// starting with a capital) begins, and is not already the whole word.
    public static func street(_ prefix: String) -> String? {
        guard prefix.count >= 4, let first = prefix.first, first.isUppercase else { return nil }
        let p = prefix.lowercased()
        return streetsLower.firstIndex { $0.count > p.count && $0.hasPrefix(p) }.map { streets[$0] }
    }

    /// The rest of a street name whose first word(s) `before` ends with
    /// (followed by a space), starting with `prefix` — the word being typed,
    /// or empty right after the space. Case is not minded: "aqq" finds "Aqq.".
    public static func continuation(of before: String, prefix: String) -> String? {
        guard before.last == " " else { return nil }
        var head = Substring(before)
        while head.last == " " { head.removeLast() }
        let token = String(head.reversed().prefix { $0 != " " && $0 != "\n" }.reversed()).lowercased()
        guard !token.isEmpty, let entries = byWord[token] else { return nil }
        let p = prefix.lowercased(), typed = head.lowercased()
        for (i, k) in entries {
            let words = streetWords[i]
            if k > 1 {
                // the earlier words must be there too, as whole words
                let lead = words[..<k].joined(separator: " ")
                guard typed.hasSuffix(lead) else { continue }
                let rest = typed.dropLast(lead.count)
                guard rest.isEmpty || rest.last == " " || rest.last == "\n" else { continue }
            }
            let remaining = streets[i].split(separator: " ").dropFirst(k).joined(separator: " ")
            if remaining.count > p.count, remaining.lowercased().hasPrefix(p) { return remaining }
        }
        return nil
    }

    /// Whether `word` is one of the words street names are made of, so it is
    /// not taken for a spelling slip.
    public static func isStreetWord(_ word: String) -> Bool {
        streetWordSet.contains(word.lowercased())
    }

    private static let streetsLower = streets.map { $0.lowercased() }
    private static let streetWords = streetsLower.map { $0.split(separator: " ").map(String.init) }
    /// For each word of a street name but the last: the streets it is in, and
    /// how many words of the name it ends (most used streets first).
    private static let byWord: [String: [(Int, Int)]] = {
        var d: [String: [(Int, Int)]] = [:]
        for (i, words) in streetWords.enumerated() where words.count > 1 {
            for k in 1..<words.count { d[words[k - 1], default: []].append((i, k)) }
        }
        return d
    }()
    private static let streetWordSet: Set<String> = Set(streetWords.joined().map {
        String($0.filter { $0.isLetter || $0 == "-" || $0 == "'" })
    })

    /// `base` with a place name added: a street's next word, or a town, in
    /// the middle slot; otherwise a street in the last. Appended instead if
    /// there is room, and never twice. `before` is the text before `prefix`.
    /// With `streets` false, a street is not offered from its first letters
    /// (its next word after a written first word still is).
    public static func boost(_ base: [Suggestion], prefix: String, before: String = "",
                             limit: Int, streets: Bool = true) -> [Suggestion] {
        let middle = continuation(of: before, prefix: prefix) ?? match(prefix)
        let name: String, at: Int
        if let middle { name = middle; at = min(1, limit - 1) }
        else if streets, let s = street(prefix) { name = s; at = limit - 1 }
        else { return base }
        guard !base.contains(where: { $0.word == name }) else { return base }
        var out = base
        let s = Suggestion(name: name)
        if out.count < limit { out.insert(s, at: min(at, out.count)) }
        else { out[at] = s }
        return Array(out.prefix(limit))
    }
}

extension Suggestion {
    /// A place name offered by `PlaceNames`.
    public init(name word: String) {
        self.init(word: word, frequency: 0, fromMorphology: true)
    }
}
