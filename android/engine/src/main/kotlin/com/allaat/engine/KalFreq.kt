package com.allaat.engine

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/** Corpus word frequencies, sorted so a prefix maps to a contiguous range (KalFreq.swift). */
class KalFreq(buffer: ByteBuffer) {
    private val base = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
    val count: Int
    private val offArr = 24
    private val cntArr: Int
    private val blob: Int

    companion object {
        fun map(file: File): KalFreq = RandomAccessFile(file, "r").use { raf ->
            KalFreq(raf.channel.map(FileChannel.MapMode.READ_ONLY, 0, raf.length()))
        }
    }

    init {
        if (base.limit() < 24) throw EngineException("kal.frq too short")
        if (String(ByteArray(8) { base.get(it) }, Charsets.US_ASCII) != "KALFRQ01") throw EngineException("bad magic in kal.frq")
        count = base.getInt(8)
        val bloblen = base.getInt(12)
        cntArr = offArr + (count + 1) * 4
        blob = cntArr + count * 4
        if (blob + bloblen > base.limit()) throw EngineException("kal.frq truncated")
    }

    fun wordOffset(i: Int): Int = base.getInt(offArr + i * 4)
    fun wordLength(i: Int): Int = wordOffset(i + 1) - wordOffset(i)
    fun frequency(i: Int): Long = base.getInt(cntArr + i * 4).toLong() and 0xFFFFFFFFL
    fun wordBytes(i: Int): ByteArray { val o = blob + wordOffset(i); return ByteArray(wordLength(i)) { base.get(o + it) } }
    fun word(i: Int): String = wordBytes(i).toString(Charsets.UTF_8)

    private fun compare(i: Int, p: ByteArray, n: Int): Int {
        val l = wordLength(i); val m = minOf(l, n); val o = blob + wordOffset(i)
        for (k in 0 until m) {
            val x = base.get(o + k).toInt() and 0xFF; val y = p[k].toInt() and 0xFF
            if (x != y) return x - y
        }
        return if (l < n) -1 else 0
    }

    fun lowerBound(p: ByteArray): Int {
        var lo = 0; var hi = count
        while (lo < hi) { val m = lo + (hi - lo) / 2; if (compare(m, p, p.size) < 0) lo = m + 1 else hi = m }
        return lo
    }

    fun wordID(bytes: ByteArray): Int? {
        if (bytes.isEmpty()) return null
        val i = lowerBound(bytes)
        if (i >= count || wordLength(i) != bytes.size || compare(i, bytes, bytes.size) != 0) return null
        return i
    }

    fun range(prefix: ByteArray): IntRange {
        if (prefix.isEmpty()) return IntRange.EMPTY
        val lo = lowerBound(prefix)
        var hi = lo
        while (hi < count) {
            if (wordLength(hi) < prefix.size || compare(hi, prefix, prefix.size) != 0) break
            hi++
        }
        return lo until hi
    }
}

/** Next-word bigrams (KalBigram.swift). Word ids reference kal.frq. */
class KalBigram(buffer: ByteBuffer) {
    private val base = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
    val leftCount: Int
    val pairCount: Int
    private val leftArr = 24
    private val offArr: Int
    private val pairsArr: Int

    companion object {
        fun map(file: File): KalBigram = RandomAccessFile(file, "r").use { raf ->
            KalBigram(raf.channel.map(FileChannel.MapMode.READ_ONLY, 0, raf.length()))
        }
    }

    init {
        if (base.limit() < 24) throw EngineException("kal.bg too short")
        if (String(ByteArray(8) { base.get(it) }, Charsets.US_ASCII) != "KALBG001") throw EngineException("bad magic in kal.bg")
        leftCount = base.getInt(8); pairCount = base.getInt(12)
        offArr = leftArr + leftCount * 4
        pairsArr = offArr + (leftCount + 1) * 4
        if (pairsArr + pairCount * 8 > base.limit()) throw EngineException("kal.bg truncated")
    }

    private fun left(i: Int): Long = base.getInt(leftArr + i * 4).toLong() and 0xFFFFFFFFL
    private fun off(i: Int): Int = base.getInt(offArr + i * 4)

    /** Continuations of the word with this kal.frq id: (rightID, count), best first. */
    fun pairs(after: Int): List<Pair<Int, Long>> {
        val id = after.toLong()
        var lo = 0; var hi = leftCount
        while (lo < hi) { val m = lo + (hi - lo) / 2; if (left(m) < id) lo = m + 1 else hi = m }
        if (lo >= leftCount || left(lo) != id) return emptyList()
        return (off(lo) until off(lo + 1)).map {
            Pair(base.getInt(pairsArr + it * 8), base.getInt(pairsArr + it * 8 + 4).toLong() and 0xFFFFFFFFL)
        }
    }
}
