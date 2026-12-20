import XCTest
@testable import KalaallisutEngine

/// Data files live in the repo's build/ directory, beside the package.
private func dataPath(_ name: String) -> String {
    URL(fileURLWithPath: #filePath)          // .../Tests/KalaallisutEngineTests/EngineTests.swift
        .deletingLastPathComponent()          // KalaallisutEngineTests
        .deletingLastPathComponent()          // Tests
        .deletingLastPathComponent()          // KalaallisutEngine
        .deletingLastPathComponent()          // repo root
        .appendingPathComponent("build/\(name)").path
}

final class EngineTests: XCTestCase {
    // mmap is cheap (nothing is read at open), so a fresh one per test is fine.
    private lazy var p: Predictor = {
        do {
            return try Predictor(dfaPath: dataPath("kal.dfa"), freqPath: dataPath("kal.frq"),
                                 bigramPath: dataPath("kal.bg"))
        } catch {
            fatalError("build/kal.dfa and build/kal.frq missing — run `cd tools && make all` first: \(error)")
        }
    }()

    // MARK: - the automaton

    func testAcceptsWellFormedWords() {
        for w in ["illu", "Nuuk", "illoqarfik", "illoqarfimmi", "oqarpoq", "kalaallisut",
                  "pissanganartumik", "qimmit", "nuannaarpoq", "atuarfik", "inuit",
                  "angut", "aningaasat", "naalakkersuisut", "oqaasileriffik", "Nuummi"] {
            XCTAssertTrue(p.isValid(w), "should accept \(w)")
        }
    }

    func testRejectsIllFormedWords() {
        // The analyser does not accept arbitrary stems, so foreign words that
        // have not been lexicalised are rejected even with Greenlandic endings.
        for w in ["asdfgh", "qqqqq", "xyzzy", "illoqarfikk", "zzzz", "Facebookimi", "xyzimi"] {
            XCTAssertFalse(p.isValid(w), "should reject \(w)")
        }
    }

    func testCaseDistinguishesProperNounsFromSentenceInitialCapitals() {
        // This is what makes corpus case-folding correct rather than guesswork.
        XCTAssertTrue(p.isValid("Nuummi"))      // proper noun
        XCTAssertTrue(p.isValid("Kalaallit"))   // proper noun
        XCTAssertTrue(p.isValid("angut"))
        XCTAssertFalse(p.isValid("Angut"))      // only ever a sentence-initial capital
        XCTAssertTrue(p.isValid("meeqqat"))
        XCTAssertFalse(p.isValid("Meeqqat"))
    }

    func testEmptyAndInvalidPrefixes() {
        XCTAssertTrue(p.complete("").isEmpty)
        XCTAssertTrue(p.complete("zzzzzz").isEmpty)
    }

    // MARK: - ranking

    func testCorpusHitsAreFrequencyOrdered() throws {
        try XCTSkipIf(p.freq.count == 0, "built with SOURCES=fst: no corpus bundled")
        let s = p.complete("illoqarfi", limit: 8)
        XCTAssertFalse(s.isEmpty)
        let corpus = s.filter { !$0.fromMorphology }
        XCTAssertGreaterThan(corpus.count, 3)
        for (a, b) in zip(corpus, corpus.dropFirst()) {
            XCTAssertGreaterThanOrEqual(a.frequency, b.frequency, "not frequency-ordered")
        }
    }

    func testFrequencyRankingBeatsShortestFirst() throws {
        try XCTSkipIf(p.freq.count == 0, "built with SOURCES=fst: no corpus bundled")
        // Shortest-first would put "illoqarfia"/"illoqarfii" on top; frequency
        // puts the forms people actually type there.
        let top = p.complete("illoqarfi", limit: 3).map(\.word)
        XCTAssertTrue(top.contains("illoqarfiit"), "got \(top)")
        XCTAssertFalse(top.contains("illoqarfia"), "got \(top)")
    }

    func testEveryCompletionStartsWithThePrefixUpToCase() {
        // The first character may legitimately differ in case: a lowercase
        // prefix can reach proper nouns ("nuum" -> Nuummi) and an
        // auto-capitalised prefix reaches lowercase corpus words.
        for prefix in ["illoqarfi", "Illoqarfi", "oqar", "nuannaars", "kalaal", "atuarf", "a", "i"] {
            for s in p.complete(prefix, limit: 8) {
                XCTAssertTrue(s.word.lowercased().hasPrefix(prefix.lowercased()),
                              "\(s.word) does not start with \(prefix)")
                XCTAssertNotEqual(s.word, prefix)
            }
        }
    }

    // MARK: - case-aware lookup

    func testSentenceStartCapitalisationStillPredicts() {
        // The keyboard auto-capitalises sentence starts while both the corpus
        // and the analyser know these words lowercase. Regression: byte-exact
        // lookup gave the first word of every sentence no predictions at all.
        for prefix in ["Illoqarfi", "Angut"] {
            let got = p.complete(prefix, limit: 8).map(\.word)
            XCTAssertFalse(got.isEmpty, "no predictions for \(prefix)")
            for w in got { XCTAssertTrue(w.hasPrefix(prefix), "\(w) lost the capital of \(prefix)") }
        }
    }

    func testLowercasePrefixReachesProperNouns() {
        // "europa" is not a word but "Europa" is, so a lowercase prefix must
        // fold to the capitalised proper noun. (A prefix like "nuum" is a bad
        // test: "nuuk" is also a common noun, so its lowercase forms rightly
        // come first when there is no corpus to rank Nuummi above them.)
        let top = p.complete("europ", limit: 8).map(\.word)
        XCTAssertTrue(top.contains("Europa"), "got \(top)")
    }

    // MARK: - next-word prediction

    func testNextWordsComeFromBigrams() throws {
        try XCTSkipIf((p.bigram?.pairCount ?? 0) == 0, "built with SOURCES=fst: no bigrams bundled")
        let next = p.nextWords(after: "Kalaallit", limit: 3).map(\.word)
        XCTAssertEqual(next.first, "Nunaanni", "got \(next)")
    }

    func testNextWordsForUnknownWordAreEmpty() {
        XCTAssertTrue(p.nextWords(after: "zzzzqq").isEmpty)
    }

    func testMorphologicalCompletionsAreAlwaysValidWords() {
        // Morphology-sourced suggestions come from walking the automaton, so
        // they are valid by construction. Word-list suggestions need not be:
        // the list includes dictionary headwords the analyser lacks (place
        // names, loanwords like "ministeri"), which is the point of having it.
        for prefix in ["illoqarfi", "nuannaars", "oqar", "pissangana"] {
            for s in p.complete(prefix, limit: 8) where s.fromMorphology {
                XCTAssertTrue(p.isValid(s.word), "\(s.word) is not accepted by the automaton")
            }
        }
    }

    func testSupplementaryWordsAreOfferedEvenThoughTheAutomatonRejectsThem() throws {
        try XCTSkipIf(p.freq.count == 0, "built with SOURCES=fst: no corpus bundled")
        // "ministeri" is a real word people type that lang-kal does not accept;
        // it reaches the user through the dictionary-sourced word list.
        XCTAssertFalse(p.isValid("ministeri"))
        XCTAssertTrue(p.complete("ministe", limit: 8).contains { $0.word == "ministeri" })
    }

    // MARK: - morphology

    func testMorphologyFillsWhereCorpusRunsOut() {
        // No corpus of this size holds every form of a polysynthetic language.
        let s = p.complete("nuannaars", limit: 8)
        XCTAssertEqual(s.count, 8, "got \(s.map(\.word))")
        XCTAssertTrue(s.contains { $0.fromMorphology }, "expected morphological fallback")
    }

    func testRankingFollowsHowTheWordIsBuilt() {
        // Completions are ranked by their cheapest analysis: a lexicalised stem
        // in citation form first, then inflected and derived forms. Shortest-
        // first ranking offered "oqarpa", "meeqaa" and "atuarfingaa" on top.
        XCTAssertEqual(p.complete("oqarp", limit: 3).first?.word, "oqarpoq")
        XCTAssertEqual(p.complete("mee", limit: 3).first?.word, "meeraq")
        XCTAssertEqual(p.complete("atuarf", limit: 3).first?.word, "atuarfik")
        XCTAssertEqual(p.complete("qimm", limit: 3).first?.word, "qimmeq")
    }

    func testRankingOrderIsMonotonic() {
        // Within one spelling of the prefix, the ranking score (cost weighed
        // against length) never decreases down the list: the search is exact
        // best-first, not a truncated walk.
        var st = KalDFA.State(), cp = KalDFA.Copy()
        for prefix in ["illoqarfi", "nuannaars", "oqar", "a", "qa"] {
            var last = -1
            for s in p.complete(prefix, limit: 8) where s.word.hasPrefix(prefix) {
                guard let (ws, cost) = p.dfa.weightedWalk(Array(s.word.utf8), scratch: &st, copy: &cp) else {
                    return XCTFail("\(s.word) not walkable")
                }
                p.dfa.load(state: ws.state, into: &st)
                p.dfa.load(copy: ws.copy, of: st, into: &cp)
                let total = (cost + cp.finalWeight) * Predictor.costWeight + s.word.utf8.count * Predictor.lengthWeight
                XCTAssertGreaterThanOrEqual(total, last, "\(s.word) ranks better than the one before it")
                last = total
            }
        }
    }

    func testEverydayFormsAreSuggested() {
        // Pure cost order never offered these: long rare stems (and clitics
        // spelled out in the analyser, priced at 0 until fixed) took all
        // three slots.
        XCTAssertTrue(p.complete("illu", limit: 3).contains { $0.word == "illut" })
        XCTAssertEqual(p.complete("illum", limit: 3).first?.word, "illumi")
        XCTAssertTrue(p.complete("qimm", limit: 3).contains { $0.word == "qimmit" })
        XCTAssertEqual(p.complete("illoqarfi", limit: 3).first?.word, "illoqarfik")
        XCTAssertTrue(p.complete("kalaall", limit: 3).contains { $0.word == "kalaallit" })
        XCTAssertEqual(p.complete("europ", limit: 3).first?.word, "Europa")      // names still reachable
    }

    func testCapitalisedPrefixPrefersCommonWords() {
        // At a sentence start the keyboard capitalises for the user, so at equal
        // cost a lowercase word (shown capitalised) beats a proper noun.
        let top = p.complete("Mee", limit: 3).map(\.word)
        XCTAssertEqual(top.first, "Meeraq", "got \(top)")
    }

    func testDistanceToFinalIsConsistent() {
        var st = KalDFA.State()
        // From a state reached by a complete word, distance must be 0.
        guard let s = p.dfa.walk("illoqarfik", scratch: &st) else { return XCTFail("walk failed") }
        XCTAssertEqual(p.dfa.distanceToFinal(s), 0)
        // From a proper prefix it must be positive but reachable.
        guard let s2 = p.dfa.walk("illoqarf", scratch: &st) else { return XCTFail("walk failed") }
        let d = p.dfa.distanceToFinal(s2)
        XCTAssertGreaterThan(d, 0)
        XCTAssertLessThan(d, 255)
    }

    // MARK: - personal learning

    private func freshLexicon() -> PersonalLexicon {
        let suite = "kukkuniiaat.tests.\(UUID().uuidString)"
        return PersonalLexicon(defaults: UserDefaults(suiteName: suite)!, capacity: 50)
    }

    func testLearnedWordsArePromoted() {
        let lex = freshLexicon()
        let before = p.complete("illoqarfi", limit: 3, personal: lex).map(\.word)
        XCTAssertFalse(before.first == "illoqarfiup", "precondition: got \(before)")
        lex.learn("illoqarfiup")                      // typed once: not yet
        XCTAssertNotEqual(p.complete("illoqarfi", limit: 3, personal: lex).first?.word, "illoqarfiup")
        lex.learn("illoqarfiup")                      // typed twice: promoted
        XCTAssertEqual(p.complete("illoqarfi", limit: 3, personal: lex).first?.word, "illoqarfiup")
    }

    func testPickedSuggestionIsPromotedAtOnce() {
        let lex = freshLexicon()
        lex.learn("atuarfiup", weight: 2)
        XCTAssertEqual(p.complete("atuarf", limit: 3, personal: lex).first?.word, "atuarfiup")
    }

    func testLearnedWordsReachSentenceStart() {
        let lex = freshLexicon()
        lex.learn("illoqarfiup", weight: 2)
        XCTAssertEqual(p.complete("Illoqarfi", limit: 3, personal: lex).first?.word, "Illoqarfiup")
    }

    func testScoresFade() {
        let lex = freshLexicon()
        let then = Date(timeIntervalSinceNow: -60 * 86_400)           // two half-lives ago
        lex.learn("illoqarfiup", weight: 2, now: then)
        XCTAssertEqual(lex.score("illoqarfiup"), 0.5, accuracy: 0.01)
        XCTAssertNotEqual(p.complete("illoqarfi", limit: 3, personal: lex).first?.word, "illoqarfiup")
    }

    func testForgetAllErasesEverything() {
        let lex = freshLexicon()
        lex.learn("illoqarfiup", weight: 2); lex.save()
        lex.forgetAll()
        XCTAssertEqual(lex.count, 0)
        XCTAssertNotEqual(p.complete("illoqarfi", limit: 3, personal: lex).first?.word, "illoqarfiup")
    }

    func testStoreIsBounded() {
        let lex = freshLexicon()                     // capacity 50
        for i in 0..<200 { lex.learn("w\(i)x") }
        XCTAssertLessThanOrEqual(lex.count, 50)
    }

    func testUnknownWordsNeedThreeUses() {
        let lex = freshLexicon()
        XCTAssertNil(p.learnableForm("qanorippamita", sentenceStart: false))    // analyser rejects it
        let form = p.unknownForm("qanorippamita", sentenceStart: false)!
        lex.learn(form, unknown: true); lex.learn(form, unknown: true)
        XCTAssertFalse(lex.knows(form))
        XCTAssertFalse(p.complete("qanorip", limit: 3, personal: lex).contains { $0.word == form })
        lex.learn(form, unknown: true)
        XCTAssertTrue(lex.knows(form))
        XCTAssertEqual(p.complete("qanorip", limit: 3, personal: lex).first?.word, form)
    }

    func testCorrectingAnUnknownWordForgetsIt() {
        let lex = freshLexicon()
        for _ in 0..<3 { lex.learn("angisuuvok", unknown: true) }
        XCTAssertTrue(lex.knows("angisuuvok"))
        lex.rejected("angisuuvok")
        XCTAssertFalse(lex.knows("angisuuvok"))
        lex.learn("illoqarfik", weight: 2); lex.rejected("illoqarfik")       // real words stay
        XCTAssertTrue(lex.knows("illoqarfik"))
    }

    func testLexiconSurvivesReload() {
        let suite = "kukkuniiaat.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        let a = PersonalLexicon(defaults: d)
        for _ in 0..<3 { a.learn("qanorippamita", unknown: true) }
        a.learn("illoqarfik", weight: 2)
        a.save(); a.flush()
        let b = PersonalLexicon(defaults: d)
        XCTAssertTrue(b.knows("qanorippamita"))
        XCTAssertTrue(b.knows("illoqarfik"))
    }

    func testOnlyValidWordsAreLearnable() {
        XCTAssertEqual(p.learnableForm("illoqarfik", sentenceStart: false), "illoqarfik")
        XCTAssertNil(p.learnableForm("illoqarfikk", sentenceStart: false))       // typo
        XCTAssertEqual(p.learnableForm("Illoqarfik", sentenceStart: true), "illoqarfik")
        XCTAssertEqual(p.learnableForm("Nuummi", sentenceStart: false), "Nuummi")
        XCTAssertNil(p.learnableForm("a", sentenceStart: false))
    }

    // MARK: - emoji hints

    func testEmojiHintsFollowTheStem() {
        XCTAssertEqual(EmojiHints.emoji(for: "nuannaarpunga"), "😊")
        XCTAssertEqual(EmojiHints.emoji(for: "Nuannaarpunga"), "😊")       // sentence start
        XCTAssertEqual(EmojiHints.emoji(for: "aliasuppoq"), "😢")
        XCTAssertEqual(EmojiHints.emoji(for: "qujanaq"), "🙏")
        XCTAssertEqual(EmojiHints.emoji(for: "asavakkit"), "❤️")
        XCTAssertEqual(EmojiHints.emoji(for: "kaavunga"), "🍽️")
    }

    func testNegationChangesTheEmoji() {
        XCTAssertEqual(EmojiHints.emoji(for: "nuannaanngilanga"), "😞")    // not happy
        XCTAssertEqual(EmojiHints.emoji(for: "nuannaarsinnaanngilaq"), "😞") // cannot be happy
        XCTAssertEqual(EmojiHints.emoji(for: "ajunngilaq"), "👍")          // not bad: fine
        XCTAssertNil(EmojiHints.emoji(for: "qianngilaq"))                  // not crying: nothing
    }

    func testUnrelatedWordsGetNoEmoji() {
        XCTAssertNil(EmojiHints.emoji(for: "asappaa"))          // washes it (not asa- love)
        XCTAssertEqual(EmojiHints.emoji(for: "illu"), "🏠")      // added on request
        XCTAssertNil(EmojiHints.emoji(for: "kaaviaartoq"))      // not kaa- hungry
        XCTAssertNil(EmojiHints.emoji(for: "qu"))
    }

    func testEveryHintedFormIsAWord() {
        // The whole-word entries must be words the analyser accepts.
        for w in ["qujanaq", "aluu", "kaavunga", "ajussoq"] { XCTAssertTrue(p.isValid(w), w) }
    }

    // MARK: - spelling

    func testCorrectsCommonTypos() {
        XCTAssertEqual(p.corrections(of: "angisuuvok").first?.word, "angisuuvoq")      // wrong letter
        XCTAssertEqual(p.corrections(of: "illoqarfikk").first?.word, "illoqarfik")     // extra letter
        XCTAssertEqual(p.corrections(of: "illoqrafik").first?.word, "illoqarfik")      // swapped pair
        XCTAssertEqual(p.corrections(of: "atuarfk").first?.word, "atuarfik")           // missing letter
        XCTAssertEqual(p.corrections(of: "naalakersuisut").first?.word, "naalakkersuisut") // missing double
        XCTAssertEqual(p.corrections(of: "aallarpunnga").first?.word, "aallarpunga")   // extra double
        XCTAssertEqual(p.corrections(of: "iluaqutaavok").first?.word, "iluaqutaavoq")  // k for q
    }

    func testCorrectionsAreRealWordsAndKeepTheCapital() {
        let s = p.corrections(of: "Angisuuvok")
        XCTAssertEqual(s.first?.word, "Angisuuvoq")
        for c in p.corrections(of: "illoqarfikk") { XCTAssertTrue(p.isValid(c.word), c.word) }
    }

    func testRealWordsAreNotCorrected() {
        XCTAssertTrue(p.corrections(of: "illoqarfik").isEmpty)
        XCTAssertTrue(p.corrections(of: "Illoqarfik", sentenceStart: true).isEmpty)
        // Mid-sentence the capital is the writer's: "Nuumi" is not a name.
        XCTAssertEqual(p.corrections(of: "Nuumi", sentenceStart: false).first?.word, "Nuummi")
    }

    func testNothingCloseMeansNoCorrections() {
        XCTAssertTrue(p.corrections(of: "xyzzyqwv").isEmpty)
    }

    /// Words from the frequency list that start exactly as typed are never
    /// pushed out by slip guesses (a device showed "Berit", "Nerrivik" and
    /// "Jeriko" for "Neri" instead of "Nerisassat", "Neriuppunga"…).
    func testSlipGuessesNeverDisplaceExactFrequencyWords() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kal-slip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = dir.appendingPathComponent("w.freq"), bin = dir.appendingPathComponent("w.frq")
        try "nerisassat\t40\nneriuppunga\t30\nnerissaagut\t20\nasavakkit\t10\n"
            .write(to: text, atomically: true, encoding: .utf8)
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: dataPath("build_freqbin"))
        tool.arguments = [text.path, bin.path]
        try tool.run(); tool.waitUntilExit()
        XCTAssertEqual(tool.terminationStatus, 0)
        let q = try Predictor(dfaPath: dataPath("kal.dfa"), freqPath: bin.path, bigramPath: nil)
        XCTAssertEqual(q.completeForgiving("Neri", limit: 3, personal: nil).map(\.word),
                       ["Nerisassat", "Neriuppunga", "Nerissaagut"])
        XCTAssertEqual(q.completeForgiving("neri", limit: 3, personal: nil).map(\.word),
                       ["nerisassat", "neriuppunga", "nerissaagut"])
        // one exact frequency word: it leads; the rest still compete as before
        XCTAssertEqual(q.completeForgiving("Asav", limit: 3, personal: nil).first?.word, "Asavakkit")

        // Corrections: among equally close words one from the frequency list
        // wins ("piarpooq": piaarpoq and piiarpoq are both one slip away).
        let plain = try Predictor(dfaPath: dataPath("kal.dfa"), freqPath: dataPath("kal.frq"), bigramPath: nil)
        XCTAssertEqual(plain.corrections(of: "piarpooq", sentenceStart: false).first?.word, "piaarpoq")
        let fw = dir.appendingPathComponent("p.freq"), fb = dir.appendingPathComponent("p.frq")
        try "piiarpoq\t5\n".write(to: fw, atomically: true, encoding: .utf8)
        let t2 = Process()
        t2.executableURL = URL(fileURLWithPath: dataPath("build_freqbin"))
        t2.arguments = [fw.path, fb.path]
        try t2.run(); t2.waitUntilExit()
        let r = try Predictor(dfaPath: dataPath("kal.dfa"), freqPath: fb.path, bigramPath: nil)
        XCTAssertEqual(r.corrections(of: "piarpooq", sentenceStart: false).first?.word, "piiarpoq")

        // A word learned in lowercase, offered capitalised at a sentence
        // start, must not switch that off (it did on a device: "Neri" →
        // Berit, Nerrivik, Jeriko once "nerivoq" had been typed).
        let lex = freshLexicon()
        lex.learn("nerivoq", weight: 2)
        XCTAssertEqual(q.completeForgiving("Neri", limit: 4, personal: lex).map(\.word),
                       ["Nerivoq", "Nerisassat", "Neriuppunga", "Nerissaagut"])
        XCTAssertEqual(q.completeForgiving("neri", limit: 4, personal: lex).map(\.word),
                       ["nerivoq", "nerisassat", "neriuppunga", "nerissaagut"])
    }

    func testCorrectionIsFastEnough() {
        let words = ["angisuuvok", "illoqarfikk", "atuarfk", "kalaallisuut", "naalakkersuisuut", "oqarpuq"]
        let t0 = Date()
        for _ in 0..<20 { for w in words { _ = p.corrections(of: w) } }
        let ms = Date().timeIntervalSince(t0) * 1000 / Double(20 * words.count)
        print("correction: \(String(format: "%.2f", ms)) ms/word")
        XCTAssertLessThan(ms, 20)
    }

    // MARK: - performance

    func testPredictionIsFastEnoughForAKeyboard() {
        let prefixes = ["illoqarfi", "oqarp", "atuar", "nuannaar", "qimmi", "kalaal", "inu", "naalak"]
        let t0 = Date()
        let reps = 500
        for _ in 0..<reps { for x in prefixes { _ = p.complete(x, limit: 8) } }
        let ms = Date().timeIntervalSince(t0) * 1000 / Double(reps * prefixes.count)
        print("prediction: \(String(format: "%.3f", ms)) ms/query")
        // A keyboard frame budget is ~16 ms; this must not come close.
        XCTAssertLessThan(ms, 2.0, "prediction too slow: \(ms) ms")
    }
}
