package com.allaat.engine

import java.util.PriorityQueue

/** A predicted word (Suggestion in Predictor.swift). */
data class Suggestion(
    val word: String,
    val frequency: Long = 0,
    /** From the automaton rather than the corpus. */
    val fromMorphology: Boolean = true,
    /** An emoji offered for the word just typed. */
    val isEmoji: Boolean = false,
    /** A correction for the word before the cursor; picking it replaces that word. */
    val replacesPrevious: Boolean = false,
) {
    companion object {
        fun emoji(e: String) = Suggestion(e, 0, false, isEmoji = true)
    }
}

/**
 * Greenlandic word prediction — a port of Predictor.swift, which mirrors
 * tools/kalpredict.h. Same data, same ranking, same results; the golden
 * tests compare this with the Swift `kalpredict` tool word for word.
 */
class Predictor(val dfa: KalDFA, val freq: KalFreq? = null, val bigram: KalBigram? = null) {

    companion object {
        /** Ranking: costWeight × cost + lengthWeight × letters (see Predictor.swift). */
        const val COST_WEIGHT = 5
        const val LENGTH_WEIGHT = 6
        /** Half units a name pays when reached by case folding. */
        const val NAME_PENALTY = 4
        private const val SEARCH_CAP = 20_000
        private const val MAX_EXTRA_LIMIT = 36

        internal fun score(cost: Int, len: Int): Int =
            if (COST_WEIGHT > 0) cost * COST_WEIGHT + len * LENGTH_WEIGHT else cost
    }

    private val scratch = KalDFA.State()
    private val copyScratch = KalDFA.Copy()

    /** Is this a well-formed Greenlandic word? */
    fun isValid(word: String): Boolean = dfa.accepts(word)

    // MARK: - completion

    private class Top(val w: ByteArray, val c: Long)

    fun complete(prefix: String, limit: Int = 8, maxExtraBytes: Int = 7): List<Suggestion> {
        val pbytes = prefix.toByteArray(Charsets.UTF_8)
        if (pbytes.isEmpty() || pbytes.size >= 90) return emptyList()
        val upper = CaseFold.isUpperFirst(pbytes)
        val variant = CaseFold.variantFirst(pbytes, toLower = upper)

        val top = ArrayList<Top>()
        fun better(x: Top, y: Top): Boolean {
            if (x.c != y.c) return x.c > y.c
            if (x.w.size != y.w.size) return x.w.size < y.w.size
            return compareBytes(x.w, y.w) < 0
        }
        fun insert(c: Top) {
            val i = top.indexOfFirst { it.w.contentEquals(c.w) }
            if (i >= 0) { if (c.c <= top[i].c) return; top.removeAt(i) }
            if (top.size == limit && !better(c, top[top.size - 1])) return
            if (top.size < limit) top.add(c) else top[top.size - 1] = c
            var pos = top.size - 1
            while (pos > 0 && better(top[pos], top[pos - 1])) { val t = top[pos]; top[pos] = top[pos - 1]; top[pos - 1] = t; pos-- }
        }
        fun scanCorpus(p: ByteArray, recapTo: ByteArray?) {
            val f = freq ?: return
            for (i in f.range(p)) {
                val l = f.wordLength(i)
                if (l == p.size || l >= 96) continue
                if (top.size == limit) {
                    val last = top.last(); val c = f.frequency(i)
                    if (c < last.c || (c == last.c && l > last.w.size)) continue
                }
                var w = f.wordBytes(i)
                if (recapTo != null) w = CaseFold.recap(w, recapTo)
                insert(Top(w, f.frequency(i)))
            }
        }
        scanCorpus(pbytes, null)
        if (variant != null) scanCorpus(variant, if (upper) pbytes else null)
        val out = top.map { Suggestion(it.w.toString(Charsets.UTF_8), it.c, false) }.toMutableList()
        if (out.size >= limit) return out

        val want = minOf(limit, 64)
        val found = ArrayList(morphological(pbytes, null, upper, want, maxExtraBytes))
        if (variant != null) found += morphological(variant, if (upper) pbytes else null, !upper, want, maxExtraBytes)

        fun morphBetter(x: MorphHit, y: MorphHit): Boolean {
            if (COST_WEIGHT > 0) {
                val sx = (x.cost + (if (x.proper) NAME_PENALTY else 0)) * COST_WEIGHT + x.word.size * LENGTH_WEIGHT
                val sy = (y.cost + (if (y.proper) NAME_PENALTY else 0)) * COST_WEIGHT + y.word.size * LENGTH_WEIGHT
                if (sx != sy) return sx < sy
            }
            if (x.cost != y.cost) return x.cost < y.cost
            if (x.proper != y.proper) return !x.proper
            if (x.word.size != y.word.size) return x.word.size < y.word.size
            return compareBytes(x.word, y.word) < 0
        }
        // stable insertion sort, as in kalpredict.h
        for (i in 1 until found.size) {
            val x = found[i]; var j = i
            while (j > 0 && morphBetter(x, found[j - 1])) { found[j] = found[j - 1]; j-- }
            found[j] = x
        }
        for (h in found) {
            if (out.size >= limit) break
            val s = h.word.toString(Charsets.UTF_8)
            if (out.any { it.word == s }) continue
            out.add(Suggestion(s, 0, true))
        }
        return out
    }

    // MARK: - next word

    fun nextWords(after: String, limit: Int = 8): List<Suggestion> {
        val bg = bigram ?: return emptyList()
        val f = freq ?: return emptyList()
        val wbytes = after.toByteArray(Charsets.UTF_8)
        if (wbytes.isEmpty() || wbytes.size >= 96) return emptyList()
        val out = ArrayList<Suggestion>()
        for (attempt in 0 until 2) {
            if (out.isNotEmpty()) break
            var q = wbytes
            if (attempt == 1) q = CaseFold.variantFirst(wbytes, CaseFold.isUpperFirst(wbytes)) ?: break
            val id = f.wordID(q) ?: continue
            for ((r, c) in bg.pairs(id)) {
                if (out.size >= limit) break
                if (f.wordLength(r) >= 96) continue
                out.add(Suggestion(f.word(r), c, false))
            }
        }
        return out
    }

    // MARK: - morphology

    private class MorphHit(val word: ByteArray, val cost: Int, val proper: Boolean)

    private class Node(val cost: Int, val bytes: ByteArray, val emit: Boolean, val state: Int, val copy: Int)

    private val nodeOrder = Comparator<Node> { a, b ->
        val sa = score(a.cost, a.bytes.size); val sb = score(b.cost, b.bytes.size)
        when {
            sa != sb -> sa.compareTo(sb)
            a.cost != b.cost -> a.cost.compareTo(b.cost)
            a.bytes.size != b.bytes.size -> a.bytes.size.compareTo(b.bytes.size)
            else -> {
                val c = compareBytes(a.bytes, b.bytes)
                if (c != 0) c else if (a.emit == b.emit) 0 else if (a.emit) -1 else 1
            }
        }
    }

    /**
     * Best-first completion by morphological cost (see Predictor.swift). The
     * order is total — each node is a distinct string, a word's emission sorts
     * before its expansion — so any correct heap pops the same sequence.
     */
    private fun morphological(prefix: ByteArray, recapTo: ByteArray?, proper: Boolean,
                              limit: Int, maxExtraBytes: Int): List<MorphHit> {
        if (limit <= 0) return emptyList()
        val start = dfa.weightedWalk(prefix, scratch, copyScratch) ?: return emptyList()
        val maxExtra = minOf(maxExtraBytes, MAX_EXTRA_LIMIT)
        val heap = PriorityQueue(256, nodeOrder)
        heap.add(Node(0, ByteArray(0), false, start.state, start.copy))
        val found = ArrayList<MorphHit>()
        var pops = 0
        val st = KalDFA.State()
        val cp = KalDFA.Copy()
        val sym = ByteBuf()

        while (heap.isNotEmpty() && found.size < limit) {
            if (pops >= SEARCH_CAP) break
            pops++
            val x = heap.poll()
            if (x.emit) {
                var w = prefix + x.bytes
                if (recapTo != null) w = CaseFold.recap(w, recapTo)
                found.add(MorphHit(w, start.cost + x.cost, proper))
                continue
            }
            dfa.load(x.state, st)
            dfa.loadCopy(x.copy, st, cp)
            if (st.isFinal && x.bytes.isNotEmpty() && heap.size < SEARCH_CAP) {
                heap.add(Node(x.cost + cp.finalWeight, x.bytes, true, x.state, x.copy))
            }
            for (j in 0 until st.arcCount) {
                val id = dfa.symbolID(st, j)
                val newLen = x.bytes.size + dfa.symbolLength(id)
                if (newLen > maxExtra) continue
                val tgt = st.targets[dfa.targetIndex(st, j)]
                val d = dfa.distanceToFinal(tgt)
                if (d == 255 || newLen + d > maxExtra) continue
                if (heap.size >= SEARCH_CAP) continue
                sym.truncate(0); dfa.appendSymbol(id, sym)
                heap.add(Node(x.cost + cp.weights[j], x.bytes + sym.toByteArray(), false, tgt, cp.targetCopies[j]))
            }
        }
        return found
    }

    // MARK: - inspection and learning (Inspect.swift, PersonalLexicon.swift)

    /** The morphological cost of a whole word, or null if the analyser does not accept it. */
    fun cost(word: String): Int? {
        val st = KalDFA.State(); val cp = KalDFA.Copy()
        val w = dfa.weightedWalk(word.toByteArray(Charsets.UTF_8), st, cp) ?: return null
        dfa.load(w.state, st)
        if (!st.isFinal) return null
        dfa.loadCopy(w.copy, st, cp)
        return w.cost + cp.finalWeight
    }

    /** The spelling to learn for a word the user finished or picked, or null. */
    fun learnableForm(word: String, sentenceStart: Boolean): String? {
        val n = word.codePointCount(0, word.length)
        if (n < 2 || n > 40) return null
        val b = word.toByteArray(Charsets.UTF_8)
        if (sentenceStart && CaseFold.isUpperFirst(b)) {
            val v = CaseFold.variantFirst(b, true)
            if (v != null) { val low = v.toString(Charsets.UTF_8); if (isValid(low)) return low }
        }
        return if (isValid(word)) word else null
    }

    /** The spelling to learn for a word the analyser does not know. */
    fun unknownForm(word: String, sentenceStart: Boolean): String? {
        val n = word.codePointCount(0, word.length)
        if (n < 3 || n > 40) return null
        if (!word.codePoints().allMatch { Character.isLetter(it) || it == '-'.code || it == '\''.code }) return null
        val b = word.toByteArray(Charsets.UTF_8)
        if (sentenceStart && CaseFold.isUpperFirst(b)) CaseFold.variantFirst(b, true)?.let { return it.toString(Charsets.UTF_8) }
        return word
    }
}
