package com.allaat.engine

import java.io.File
import java.util.concurrent.Executors

/**
 * Words this user types, learned on the device (PersonalLexicon.swift).
 *
 * Privacy, by construction: single words with a score, never sentences or
 * context; stored only in the keyboard's private app storage; never
 * transmitted — the Android keyboard has no internet permission at all.
 * Scores fade with a 30-day half-life.
 *
 * Stored as a small text file (word, score, day, unknown per line) rather
 * than UserDefaults; `file` null keeps it in memory only (tests, preview).
 */
class PersonalLexicon(private val file: File? = null, private val capacity: Int = 3000) {

    private class Entry(val score: Double, val day: Double, val unknown: Boolean)
    private class Undone(val count: Double, val day: Double)

    private val entries = HashMap<String, Entry>()
    private var sorted: ArrayList<String>? = null
    private val undone = HashMap<String, Undone>()
    private var unsaved = 0

    companion object {
        const val HALF_LIFE_DAYS = 30.0
        const val PROMOTE_AT = 1.5
        const val PROMOTE_UNKNOWN_AT = 2.5
        private val saver = Executors.newSingleThreadExecutor { r -> Thread(r, "allaat-lexicon").apply { isDaemon = true } }
        fun day(millis: Long = System.currentTimeMillis()): Double = millis / 86_400_000.0
    }

    init {
        file?.takeIf { it.exists() }?.forEachLine { line ->
            val f = line.split('\t')
            if (f.size == 5 && f[0] == "w") entries[f[1]] = Entry(f[2].toDouble(), f[3].toDouble(), f[4] == "1")
            if (f.size == 4 && f[0] == "u") undone[f[1]] = Undone(f[2].toDouble(), f[3].toDouble())
        }
    }

    val count: Int get() = entries.size

    private fun decayed(e: Entry, now: Double) = e.score * Math.pow(0.5, maxOf(now - e.day, 0.0) / HALF_LIFE_DAYS)

    fun score(word: String, now: Double = day()): Double = entries[word]?.let { decayed(it, now) } ?: 0.0

    /** Records one use: weight 1 for a typed word, 2 for a picked suggestion. */
    @Synchronized
    fun learn(word: String, weight: Double = 1.0, unknown: Boolean = false, now: Double = day()) {
        if (word.isEmpty() || word.length > 40) return
        undone.remove(word.lowercase())
        val old = entries[word]
        val s = (old?.let { decayed(it, now) } ?: 0.0) + weight
        entries[word] = Entry(s, now, (old?.unknown ?: true) && unknown)
        if (old == null) sorted?.let { keys ->
            val i = keys.binarySearch(word).let { if (it < 0) -it - 1 else it }
            keys.add(i, word)
        }
        if (entries.size > capacity) evict(now)
        unsaved++
        if (unsaved >= 10) save()
    }

    fun knows(word: String, now: Double = day()): Boolean {
        val e = entries[word] ?: return false
        return decayed(e, now) >= if (e.unknown) PROMOTE_UNKNOWN_AT else PROMOTE_AT
    }

    /** The user replaced this word with a correction: an unknown word is forgotten. */
    @Synchronized
    fun rejected(word: String) {
        val e = entries[word] ?: return
        if (!e.unknown) return
        entries.remove(word); sorted?.remove(word); unsaved++
    }

    /** A suggestion picked and at once deleted again. */
    @Synchronized
    fun undoPick(word: String, now: Double = day()) {
        val k = word.lowercase()
        val n = undone[k]?.let { it.count * Math.pow(0.5, maxOf(now - it.day, 0.0) / HALF_LIFE_DAYS) } ?: 0.0
        undone[k] = Undone(n + 1, now)
        entries[word]?.let { e ->
            val left = decayed(e, now) - 2
            if (left > 0.05) entries[word] = Entry(left, now, e.unknown) else { entries.remove(word); sorted?.remove(word) }
        }
        unsaved++
    }

    fun undoCount(word: String, now: Double = day()): Double =
        undone[word.lowercase()]?.let { it.count * Math.pow(0.5, maxOf(now - it.day, 0.0) / HALF_LIFE_DAYS) } ?: 0.0

    /** Undone suggestions moved last (once) or left out (twice). */
    fun demoteUndone(suggestions: List<Suggestion>, now: Double = day()): List<Suggestion> {
        if (undone.isEmpty()) return suggestions
        val keep = ArrayList<Suggestion>(); val last = ArrayList<Suggestion>()
        for (s in suggestions) {
            val n = undoCount(s.word, now)
            if (n >= 1.5) continue
            if (n >= 0.5) last.add(s) else keep.add(s)
        }
        return keep + last
    }

    private fun evict(now: Double) {
        val n = maxOf(entries.size - capacity * 9 / 10, 1)
        entries.entries.map { it.key to decayed(it.value, now) }.sortedBy { it.second }.take(n).forEach { entries.remove(it.first) }
        sorted = null
    }

    /** Learned words starting with `prefix` (longer than it), strongest first. */
    @Synchronized
    fun completions(prefix: String, now: Double = day()): List<Pair<String, Double>> {
        if (prefix.isEmpty()) return emptyList()
        val keys = sorted ?: ArrayList(entries.keys.sorted()).also { sorted = it }
        var i = keys.binarySearch(prefix).let { if (it < 0) -it - 1 else it }
        val out = ArrayList<Pair<String, Double>>()
        while (i < keys.size && keys[i].startsWith(prefix)) {
            val w = keys[i]
            val e = entries[w]
            if (w != prefix && e != null) {
                val s = decayed(e, now)
                if (s >= (if (e.unknown) PROMOTE_UNKNOWN_AT else PROMOTE_AT)) out.add(w to s)
            }
            i++
        }
        return out.sortedWith(compareByDescending<Pair<String, Double>> { it.second }.thenBy { it.first.length }.thenBy { it.first })
    }

    @Synchronized
    fun forgetAll() {
        entries.clear(); undone.clear(); sorted = null; unsaved = 0
        val f = file ?: return
        saver.execute { f.delete() }
    }

    /** Writes in the background, replacing the file atomically. */
    @Synchronized
    fun save() {
        val f = file ?: run { unsaved = 0; return }
        if (unsaved == 0) return
        unsaved = 0
        val text = buildString {
            for ((w, e) in entries) append("w\t").append(w).append('\t').append(e.score).append('\t').append(e.day).append('\t').append(if (e.unknown) 1 else 0).append('\n')
            for ((w, u) in undone) append("u\t").append(w).append('\t').append(u.count).append('\t').append(u.day).append('\n')
        }
        saver.execute {
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(text)
            tmp.renameTo(f)
        }
    }

    /** Blocks until pending saves are written (tests, teardown). */
    fun flush() { saver.submit {}.get() }
}

/** Completions with the user's own learned words first (PersonalLexicon.swift). */
fun Predictor.complete(prefix: String, limit: Int, personal: PersonalLexicon?): List<Suggestion> {
    val base = complete(prefix, limit)
    if (personal == null || limit <= 0) return base
    val pbytes = prefix.toByteArray(Charsets.UTF_8)
    val learned = personal.completions(prefix).map { it.first }.toMutableList()
    if (CaseFold.isUpperFirst(pbytes)) {
        CaseFold.variantFirst(pbytes, true)?.let { v ->
            for (w in personal.completions(v.toString(Charsets.UTF_8)).map { it.first }) {
                val shown = CaseFold.recap(w.toByteArray(Charsets.UTF_8), pbytes).toString(Charsets.UTF_8)
                if (shown !in learned) learned.add(shown)
            }
        }
    }
    if (learned.isEmpty()) return base
    val out = ArrayList<Suggestion>()
    for (w in learned) { if (out.size >= limit) break; out.add(base.firstOrNull { it.word == w } ?: Suggestion(w, 0, true)) }
    for (s in base) { if (out.size >= limit) break; if (out.none { it.word == s.word }) out.add(s) }
    return out
}
