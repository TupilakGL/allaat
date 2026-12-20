import Foundation

/// Read-only views into the engine, for tools that explain its behaviour
/// (the Kukkuniiaat Explorer Mac app). The keyboard does not use these.
extension Predictor {
    /// The morphological cost of a whole word — how it is built, as used for
    /// ranking — or nil if the analyser does not accept it.
    public func cost(of word: String) -> Int? {
        var st = KalDFA.State(), cp = KalDFA.Copy()
        guard let (ws, prefixCost) = dfa.weightedWalk(Array(word.utf8), scratch: &st, copy: &cp) else { return nil }
        dfa.load(state: ws.state, into: &st)
        guard st.isFinal else { return nil }
        dfa.load(copy: ws.copy, of: st, into: &cp)
        return prefixCost + cp.finalWeight
    }

    /// When the keyboard would first offer `word` in its three suggestions
    /// while it is being typed: the number of letters typed by then, or nil
    /// if it is only reached by typing it in full.
    public func lettersBeforeSuggested(_ word: String, slots: Int = 3) -> Int? {
        let chars = Array(word)
        guard chars.count >= 2 else { return nil }
        for k in 1..<chars.count {
            let prefix = String(chars[..<k])
            if complete(prefix, limit: slots).contains(where: { $0.word == word }) { return k }
        }
        return nil
    }
}
