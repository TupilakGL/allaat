package com.allaat.engine

/**
 * Completion that forgives one slip of the finger in what has been typed so
 * far (Slips.swift): the typed letters with one likely slip undone are tried
 * as prefixes too, and compete on the same ranking plus a penalty.
 *
 * One deliberate difference: Swift iterates a Dictionary for the key
 * neighbours, whose order varies from run to run, so among equally likely
 * slips its choice can vary. Here the order is fixed (keyboard order).
 */
const val SLIP_PENALTY = 30

fun Predictor.completeForgiving(prefix: String, limit: Int, personal: PersonalLexicon?,
                                penalty: Int = SLIP_PENALTY): List<Suggestion> {
    val base = complete(prefix, limit, personal)
    val chars = graphemes(prefix)
    if (chars.size < 3 || chars.size > 40 || !chars.all { it.codePoints().allMatch(Character::isLetter) }) return base

    val learned = personal?.let { p ->
        (p.completions(prefix).map { it.first } + p.completions(CaseFold.lowerFirst(prefix)).map { it.first }).toSet()
    } ?: emptySet()
    val front = base.takeWhile { it.word in learned }
    val rest = base.drop(front.size).map { it to rankScore(it.word) }.toMutableList()

    val tried = hashSetOf(prefix)
    val corrected = ArrayList<Pair<String, Int>>()
    for ((v, extra) in slipVariants(chars, penalty)) {
        if (!tried.add(v)) continue
        if (isPrefix(v)) corrected.add(v to extra)
    }
    corrected.sortBy { it.second }          // stable
    for ((v, extra) in corrected.take(8)) {
        for (s in complete(v, 2)) {
            if (front.any { it.word == s.word }) continue
            val score = rankScore(s.word) + extra
            val i = rest.indexOfFirst { it.first.word == s.word }
            if (i >= 0) { if (score < rest[i].second) rest[i] = rest[i].first to score; continue }
            val at = rest.indexOfFirst { it.second > score }.let { if (it < 0) rest.size else it }
            rest.add(at, s to score)
        }
    }
    return (front + rest.map { it.first }).take(limit)
}

/** The ranking score `complete` orders words by, for any word. */
fun Predictor.rankScore(word: String): Int {
    val len = word.toByteArray(Charsets.UTF_8).size
    cost(word)?.let { return it * Predictor.COST_WEIGHT + len * Predictor.LENGTH_WEIGHT }
    val low = CaseFold.lowerFirst(word)
    if (low != word) cost(low)?.let { return it * Predictor.COST_WEIGHT + len * Predictor.LENGTH_WEIGHT }
    val up = CaseFold.upperFirst(word)
    if (up != word) cost(up)?.let { return (it + Predictor.NAME_PENALTY) * Predictor.COST_WEIGHT + len * Predictor.LENGTH_WEIGHT }
    return Int.MAX_VALUE / 4
}

/** Whether any word starts with `s` (as typed, or with its first letter's case folded). */
fun Predictor.isPrefix(s: String): Boolean {
    val st = KalDFA.State()
    if (dfa.walk(s, st) >= 0) return true
    val f = CaseFold.lowerFirst(s)
    if (f != s && dfa.walk(f, st) >= 0) return true
    val u = CaseFold.upperFirst(s)
    return u != s && dfa.walk(u, st) >= 0
}

/** Neighbouring keys on the letter plane, in keyboard order. */
internal val neighbours: Map<String, List<String>> = run {
    val rows = listOf("qwertyuiop", "asdfghjkl", "zxcvbnm")
    val indent = doubleArrayOf(0.0, 0.5, 1.5)
    val pos = LinkedHashMap<String, Pair<Double, Int>>()
    for ((r, row) in rows.withIndex()) for ((i, c) in row.withIndex()) pos[c.toString()] = (indent[r] + i) to r
    pos.mapValues { (c, xr) ->
        pos.filter { (d, p) -> d != c && Math.abs(p.second - xr.second) <= 1 &&
            Math.abs(p.first - xr.first) <= (if (p.second == xr.second) 1.0 else 0.75) }.keys.toList()
    }
}

/** User-perceived characters (Swift's Character). */
internal fun graphemes(s: String): List<String> {
    val it = java.text.BreakIterator.getCharacterInstance()
    it.setText(s)
    val out = ArrayList<String>()
    var start = it.first(); var end = it.next()
    while (end != java.text.BreakIterator.DONE) { out.add(s.substring(start, end)); start = end; end = it.next() }
    return out
}

/** Every one-slip correction of `chars`, with its penalty. */
internal fun slipVariants(chars: List<String>, penalty: Int): List<Pair<String, Int>> {
    val cheap = penalty * 3 / 5
    val out = ArrayList<Pair<String, Int>>()
    fun add(cs: List<String>, p: Int) = out.add(cs.joinToString("") to p)
    for (i in chars.indices) {
        val c = chars[i]; val lower = c.lowercase(); val upper = c != lower
        fun cased(d: String) = if (upper) d.uppercase() else d
        val subs = (neighbours[lower] ?: emptyList()).map { it to penalty }.toMutableList()
        when (lower) {
            "e" -> subs.add("i" to penalty); "i" -> subs.add("e" to penalty)
            "o" -> subs.add("u" to penalty); "u" -> subs.add("o" to penalty)
            "k" -> subs.add("q" to cheap); "q" -> subs.add("k" to cheap)
        }
        for ((d, p) in subs) { val v = chars.toMutableList(); v[i] = cased(d); add(v, p) }
        run { val v = chars.toMutableList(); v.add(i + 1, c); add(v, cheap) }
        if (i > 0 && chars[i - 1] == c) { val v = chars.toMutableList(); v.removeAt(i); add(v, cheap) }
        if (i + 1 < chars.size && chars[i + 1] != c) { val v = chars.toMutableList(); v[i] = chars[i + 1]; v[i + 1] = c; add(v, penalty) }
    }
    return out
}
