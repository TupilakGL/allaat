package com.allaat.engine

/**
 * Greenlandic spelling suggestions (SpellCheck.swift): a bounded, weighted
 * edit-distance search run over the word automaton, so every suggestion is
 * a word Kukkuniiaat accepts. Distances are in half-edits; doubled-letter
 * slips, near keys, e/i, o/u and k/q are cheaper.
 */
fun Predictor.corrections(word: String, sentenceStart: Boolean = true, limit: Int = 3): List<Suggestion> {
    val wbytes = word.toByteArray(Charsets.UTF_8)
    if (wbytes.size < 2 || wbytes.size >= 60) return emptyList()
    if (learnableForm(word, sentenceStart) != null) return emptyList()
    val lower = if (CaseFold.isUpperFirst(wbytes)) CaseFold.variantFirst(wbytes, true) else null
    var found: List<ByteArray>
    var recap: ByteArray? = null
    if (sentenceStart && lower != null) {
        found = spellSearch(lower, limit + 2); recap = wbytes
        if (found.isEmpty()) { found = spellSearch(wbytes, limit + 2); recap = null }
    } else {
        found = spellSearch(wbytes, limit + 2)
        if (found.isEmpty() && lower != null) { found = spellSearch(lower, limit + 2); recap = wbytes }
    }
    val out = ArrayList<Suggestion>()
    for (w in found) {
        val b = if (recap != null) CaseFold.recap(w, recap) else w
        val s = b.toString(Charsets.UTF_8)
        if (s == word || out.any { it.word == s }) continue
        out.add(Suggestion(s, 0, true))
        if (out.size == limit) break
    }
    return out
}

private fun substitution(a: Int, b: Int, near: HashSet<Int>): Int {
    if (a == b) return 0
    if (near.contains(a shl 8 or b)) return if (near.contains(1 shl 20 or (a shl 8) or b)) 1 else 2
    return 3
}

private val nearCache = HashMap<KalDFA, HashSet<Int>>()

/** Neighbouring keys as symbol-ID pairs; case slips and long-press letters tagged closer. */
private fun Predictor.nearKeys(): HashSet<Int> = synchronized(nearCache) {
    nearCache.getOrPut(dfa) {
        val rows = listOf("qwertyuiop", "asdfghjkl", "zxcvbnm")
        val offsets = doubleArrayOf(0.0, 0.5, 1.5)
        val pairs = ArrayList<Triple<String, String, Boolean>>()
        for ((r, row) in rows.withIndex()) {
            for ((i, ch) in row.withIndex()) {
                val c = ch.toString()
                val x = i + offsets[r]
                for ((r2, row2) in rows.withIndex()) {
                    if (Math.abs(r2 - r) > 1) continue
                    for ((j, dh) in row2.withIndex()) {
                        val d = dh.toString()
                        if (d == c) continue
                        val x2 = j + offsets[r2]
                        if (Math.abs(x2 - x) <= (if (r2 == r) 1.0 else 0.75)) pairs.add(Triple(c, d, false))
                    }
                }
                pairs.add(Triple(c, c.uppercase(), true))
            }
        }
        for ((a, b) in listOf("a" to "å", "a" to "æ", "o" to "ø", "k" to "q")) {
            pairs.add(Triple(a, b, true)); pairs.add(Triple(a.uppercase(), b.uppercase(), true))
        }
        for ((a, b) in listOf("e" to "i", "o" to "u")) {
            pairs.add(Triple(a, b, false)); pairs.add(Triple(a.uppercase(), b.uppercase(), false))
        }
        val set = HashSet<Int>()
        for ((a, b, close) in pairs) {
            val ia = dfa.symbolIDs(a.toByteArray(Charsets.UTF_8)); val ib = dfa.symbolIDs(b.toByteArray(Charsets.UTF_8))
            if (ia.size != 1 || ib.size != 1 || ia[0] < 0 || ib[0] < 0) continue
            for ((x, y) in listOf(ia[0] to ib[0], ib[0] to ia[0])) {
                set.add(x shl 8 or y)
                if (close) set.add(1 shl 20 or (x shl 8) or y)
            }
        }
        set
    }
}

private class Hit(val bytes: ByteArray, val dist: Int, val cost: Int)

private fun Predictor.spellSearch(bytes: ByteArray, limit: Int): List<ByteArray> {
    val q = dfa.symbolIDs(bytes)
    val n = q.size
    val near = nearKeys()
    if (n < 2) return emptyList()
    val k = (if (n <= 4) 1 else 2) * 2
    val maxDepth = n + k / 2

    val rows = Array(maxDepth + 2) { IntArray(n + 1) }
    for (i in 0..n) rows[0][i] = i * 2
    val states = Array(maxDepth + 2) { KalDFA.State() }
    val copies = Array(maxDepth + 2) { KalDFA.Copy() }
    val path = ByteBuf()
    val syms = IntArray(maxDepth + 2) { -1 }
    val hits = ArrayList<Hit>()
    var visited = 0

    fun visit(u: Int, c: Int, d: Int, cost: Int) {
        visited++
        if (visited > 60_000) return
        dfa.load(u, states[d])
        dfa.loadCopy(c, states[d], copies[d])
        if (states[d].isFinal && d > 0 && rows[d][n] <= k) {
            val b = path.toByteArray()
            if (!b.contentEquals(bytes)) hits.add(Hit(b, rows[d][n], cost + copies[d].finalWeight))
        }
        if (d >= maxDepth) return
        for (j in 0 until states[d].arcCount) {
            val sym = dfa.symbolID(states[d], j)
            rows[d + 1][0] = (d + 1) * 2
            var best = rows[d + 1][0]
            val missing = if (d > 0 && sym == syms[d]) 1 else 2
            for (i in 1..n) {
                val extra = if (i > 1 && q[i - 1] == q[i - 2]) 1 else 2
                var v = minOf(rows[d][i - 1] + substitution(q[i - 1], sym, near),
                    rows[d + 1][i - 1] + extra, rows[d][i] + missing)
                if (i > 1 && d > 0 && q[i - 1] == syms[d] && q[i - 2] == sym) v = minOf(v, rows[d - 1][i - 2] + 2)
                rows[d + 1][i] = v
                if (v < best) best = v
            }
            if (best > k) continue
            val t = states[d].targets[dfa.targetIndex(states[d], j)]
            syms[d + 1] = sym
            val before = path.size
            dfa.appendSymbol(sym, path)
            visit(t, copies[d].targetCopies[j], d + 1, cost + copies[d].weights[j])
            path.truncate(before)
        }
    }
    visit(KalDFA.START_STATE, 0, 0, 0)

    hits.sortWith { a, b ->
        when {
            a.dist != b.dist -> a.dist - b.dist
            a.cost != b.cost -> a.cost - b.cost
            else -> {
                val l0 = Math.abs(a.bytes.size - bytes.size); val l1 = Math.abs(b.bytes.size - bytes.size)
                if (l0 != l1) l0 - l1 else compareBytes(a.bytes, b.bytes)
            }
        }
    }
    val best = hits.firstOrNull()?.dist ?: return emptyList()
    return hits.takeWhile { it.dist <= best + 2 }.take(limit).map { it.bytes }
}
