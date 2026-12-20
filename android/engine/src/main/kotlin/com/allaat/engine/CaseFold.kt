package com.allaat.engine

/**
 * First-character case folding, as CaseFold.swift: A–Z and the Danish Æ Ø Å,
 * never changing byte length.
 */
internal object CaseFold {
    fun firstLen(b: ByteArray): Int = if (b.isEmpty()) 0 else KalDFA.utf8Len(b[0].toInt() and 0xFF)

    private fun u(b: ByteArray, i: Int) = b[i].toInt() and 0xFF

    fun isUpperFirst(b: ByteArray): Boolean {
        if (b.isEmpty()) return false
        val a = u(b, 0)
        if (a in 0x41..0x5A) return true
        if (a == 0xC3 && b.size > 1) return u(b, 1) in intArrayOf(0x86, 0x98, 0x85)
        return false
    }

    /** The bytes with the first character case-swapped, or null outside the folding set. */
    fun variantFirst(b: ByteArray, toLower: Boolean): ByteArray? {
        if (b.isEmpty()) return null
        val a = u(b, 0)
        val out = b.copyOf()
        if (toLower) {
            if (a in 0x41..0x5A) { out[0] = (a + 0x20).toByte(); return out }
            if (a == 0xC3 && b.size > 1 && u(b, 1) in intArrayOf(0x86, 0x98, 0x85)) { out[1] = (u(b, 1) + 0x20).toByte(); return out }
        } else {
            if (a in 0x61..0x7A) { out[0] = (a - 0x20).toByte(); return out }
            if (a == 0xC3 && b.size > 1 && u(b, 1) in intArrayOf(0xA6, 0xB8, 0xA5)) { out[1] = (u(b, 1) - 0x20).toByte(); return out }
        }
        return null
    }

    fun lowerFirst(s: String): String =
        variantFirst(s.toByteArray(Charsets.UTF_8), true)?.toString(Charsets.UTF_8) ?: s

    fun upperFirst(s: String): String =
        variantFirst(s.toByteArray(Charsets.UTF_8), false)?.toString(Charsets.UTF_8) ?: s

    /** `word` with its first character replaced by `first`'s first character. */
    fun recap(word: ByteArray, first: ByteArray): ByteArray {
        val n = firstLen(first)
        if (word.size < n) return word
        val out = word.copyOf()
        for (i in 0 until n) out[i] = first[i]
        return out
    }
}

/** Unsigned bytewise comparison, as memcmp / Swift's [UInt8] order. */
internal fun compareBytes(a: ByteArray, b: ByteArray): Int {
    val n = minOf(a.size, b.size)
    for (i in 0 until n) {
        val x = a[i].toInt() and 0xFF; val y = b[i].toInt() and 0xFF
        if (x != y) return x - y
    }
    return a.size - b.size
}
