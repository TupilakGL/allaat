package com.allaat.engine

/**
 * Greenland's towns, settlements and streets, offered while being typed
 * (PlaceNames.swift). The street list is the same tools/streets/streets.txt
 * the iPhone app is built from (© OpenStreetMap contributors, ODbL), loaded
 * at start-up with [loadStreets].
 */
object PlaceNames {
    val all: List<String> = listOf(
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
    )

    @Volatile var streets: List<String> = emptyList(); private set
    private var streetsLower: List<String> = emptyList()
    private var streetWords: List<List<String>> = emptyList()
    private var byWord: Map<String, List<Pair<Int, Int>>> = emptyMap()
    private var streetWordSet: Set<String> = emptySet()

    /** Streets, most used first, one per line. */
    fun loadStreets(text: String) {
        val list = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val lower = list.map { it.lowercase() }
        val words = lower.map { it.split(" ") }
        val d = HashMap<String, MutableList<Pair<Int, Int>>>()
        for ((i, w) in words.withIndex()) if (w.size > 1) for (k in 1 until w.size) d.getOrPut(w[k - 1]) { ArrayList() }.add(i to k)
        streetWordSet = words.flatten().map { s -> s.filter { it.isLetter() || it == '-' || it == '\'' } }.toSet()
        byWord = d; streetWords = words; streetsLower = lower; streets = list
    }

    private fun len(s: String) = s.codePointCount(0, s.length)

    fun match(prefix: String): String? {
        if (len(prefix) < 3 || !prefix[0].isUpperCase()) return null
        val p = prefix.lowercase()
        return all.firstOrNull { len(it) > len(prefix) && it.lowercase().startsWith(p) }
    }

    fun street(prefix: String): String? {
        if (len(prefix) < 4 || !prefix[0].isUpperCase()) return null
        val p = prefix.lowercase()
        val i = streetsLower.indexOfFirst { len(it) > len(p) && it.startsWith(p) }
        return if (i >= 0) streets[i] else null
    }

    fun continuation(before: String, prefix: String): String? {
        if (!before.endsWith(" ")) return null
        val head = before.trimEnd(' ')
        val token = head.takeLastWhile { it != ' ' && it != '\n' }.lowercase()
        if (token.isEmpty()) return null
        val entries = byWord[token] ?: return null
        val p = prefix.lowercase(); val typed = head.lowercase()
        for ((i, k) in entries) {
            val words = streetWords[i]
            if (k > 1) {
                val lead = words.subList(0, k).joinToString(" ")
                if (!typed.endsWith(lead)) continue
                val rest = typed.dropLast(lead.length)
                if (!(rest.isEmpty() || rest.last() == ' ' || rest.last() == '\n')) continue
            }
            val remaining = streets[i].split(" ").filter { it.isNotEmpty() }.drop(k).joinToString(" ")
            if (len(remaining) > len(p) && remaining.lowercase().startsWith(p)) return remaining
        }
        return null
    }

    fun isStreetWord(word: String): Boolean = streetWordSet.contains(word.lowercase())

    /** `base` with a place name added (see PlaceNames.swift). */
    fun boost(base: List<Suggestion>, prefix: String, before: String = "", limit: Int): List<Suggestion> {
        val middle = continuation(before, prefix) ?: match(prefix)
        val name: String; val at: Int
        if (middle != null) { name = middle; at = minOf(1, limit - 1) }
        else { name = street(prefix) ?: return base; at = limit - 1 }
        if (base.any { it.word == name }) return base
        val out = base.toMutableList()
        val s = Suggestion(name)
        if (out.size < limit) out.add(minOf(at, out.size), s) else out[at] = s
        return out.take(limit)
    }
}

/**
 * Emoji from how a word is built (EmojiHints.swift): a hand-reviewed stem
 * list, generated from tools/sentiment/stems.tsv; loaded with [load].
 */
object EmojiHints {
    private class Stem(val emoji: String, val negatedEmoji: String?)
    private var whole: Map<String, String> = emptyMap()
    private var stems: List<Pair<String, Stem>> = emptyList()
    private var negated: List<Pair<String, Stem>> = emptyList()

    /** The table: lemma, prefixes, negated prefix, emoji, negated emoji — tab-separated lines. */
    fun load(table: String) {
        val w = HashMap<String, String>(); val s = ArrayList<Pair<String, Stem>>(); val n = ArrayList<Pair<String, Stem>>()
        for (line in table.split('\n')) {
            val f = line.split('\t')
            if (f.size != 5) continue
            val stem = Stem(f[3], f[4].ifEmpty { null })
            for (p in f[1].split(',')) if (p.startsWith("=")) w[p.drop(1)] = f[3] else s.add(p to stem)
            if (f[2].isNotEmpty()) n.add(f[2] to stem)
        }
        s.sortByDescending { it.first.length }; n.sortByDescending { it.first.length }
        whole = w; stems = s; negated = n
    }

    fun isListedWord(word: String): Boolean = whole.containsKey(word.lowercase())

    fun emoji(word: String): String? {
        val w = word.lowercase()
        if (w.codePointCount(0, w.length) < 3) return null
        whole[w]?.let { return it }
        negated.firstOrNull { w.startsWith(it.first) }?.let { return it.second.negatedEmoji }
        val m = stems.firstOrNull { w.startsWith(it.first) } ?: return null
        if (w.drop(m.first.length).contains("nngi")) return m.second.negatedEmoji
        return m.second.emoji
    }
}
