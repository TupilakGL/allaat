package com.allaat.engine

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/**
 * The Kalaallisut surface automaton — every well-formed Greenlandic word form.
 * A line-by-line port of KalaallisutEngine/Sources/KalaallisutEngine/KalDFA.swift;
 * see there for the file layout and the reasoning. Both must give the same
 * answers (android/engine golden tests compare them).
 *
 * The file is memory-mapped, as on iOS: the pages stay clean and file-backed,
 * so the system can drop them under memory pressure instead of killing the
 * keyboard. On Android the asset must be stored uncompressed (noCompress
 * "dfa") so it can be mapped straight out of the APK.
 */
class KalDFA(buffer: ByteBuffer) {
    private val base: ByteBuffer = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
    private val size = base.limit()

    val stateCount: Int
    val setCount: Int
    val symbolCount: Int

    private val offIndex: Int
    private val offData: Int
    private val offDist: Int
    private val offCbits: Int
    private val wvecOff: IntArray
    private val symOff: IntArray
    private val symLen: IntArray
    private val setOff: IntArray
    /** First byte of a symbol -> candidate IDs. */
    private val byFirstByte: Array<IntArray>

    companion object {
        const val START_STATE = 0

        /** Maps a file read-only (tests and tools; the app maps its asset). */
        fun map(file: File): KalDFA = RandomAccessFile(file, "r").use { raf ->
            KalDFA(raf.channel.map(FileChannel.MapMode.READ_ONLY, 0, raf.length()))
        }

        internal fun utf8Len(b: Int): Int = if (b >= 0xF0) 4 else if (b >= 0xE0) 3 else if (b >= 0xC0) 2 else 1
    }

    // Unaligned little-endian loads; offsets are byte-packed.
    internal fun u8(o: Int): Int = base.get(o).toInt() and 0xFF
    private fun u16(o: Int): Int = base.getShort(o).toInt() and 0xFFFF
    private fun u32(o: Int): Long = base.getInt(o).toLong() and 0xFFFFFFFFL
    private fun u64(o: Int): Long {
        if (o + 8 <= size) return base.getLong(o)
        var v = 0L
        for (i in 0 until 8) if (o + i < size) v = v or ((u8(o + i).toLong()) shl (8 * i))
        return v
    }

    init {
        if (size < 88) throw EngineException("kal.dfa too short")
        val magic = ByteArray(8) { base.get(it) }
        if (String(magic, Charsets.US_ASCII) != "KALDFA03") throw EngineException("bad magic in kal.dfa (expected KALDFA03)")
        stateCount = u32(8).toInt()
        setCount = u32(12).toInt()
        symbolCount = u32(16).toInt()
        val wvecCount = u32(20).toInt()
        val offSym = base.getLong(32).toInt()
        val offSets = base.getLong(40).toInt()
        offDist = base.getLong(48).toInt()
        offCbits = base.getLong(56).toInt()
        val offWvec = base.getLong(64).toInt()
        offIndex = base.getLong(72).toInt()
        offData = base.getLong(80).toInt()
        if (offData > size || symbolCount > 256 || setCount > 65536 ||
            offDist + stateCount > size || offCbits + stateCount > size) throw EngineException("header offsets out of range")

        symOff = IntArray(symbolCount); symLen = IntArray(symbolCount)
        val buckets = Array(256) { ArrayList<Int>() }
        var p = offSym
        for (i in 0 until symbolCount) {
            val len = u8(p); p += 1
            symOff[i] = p; symLen[i] = len
            buckets[u8(p)].add(i)
            p += len
        }
        byFirstByte = Array(256) { buckets[it].toIntArray() }

        setOff = IntArray(setCount)
        p = offSets
        for (i in 0 until setCount) { setOff[i] = p; p += 1 + u8(p) }

        wvecOff = IntArray(wvecCount)
        p = offWvec
        for (i in 0 until wvecCount) { wvecOff[i] = p; p += 1 + u8(p) }
    }

    /** Bytes from this state to the nearest final state; 255 means unreachable. */
    fun distanceToFinal(s: Int): Int = u8(offDist + s)

    // MARK: - state decoding

    /** A decoded state. `targets` is filled in place so stepping allocates nothing. */
    class State {
        var isFinal = false
        var arcCount = 0
        internal var setPtr = 0
        internal var bits = 0
        internal var idxPtr = 0
        internal var copiesPtr = 0
        var targetCount = 0
        val targets = IntArray(256)
    }

    // varint reader: returns value, advances `cursor[0]`
    private fun varint(cursor: IntArray): Long {
        var v = 0L; var shift = 0
        while (true) {
            val b = u8(cursor[0]); cursor[0]++
            v = v or ((b and 0x7F).toLong() shl shift)
            if (b and 0x80 == 0) break
            shift += 7
        }
        return v
    }
    private fun zigzag(z: Long): Long = (z ushr 1) xor -(z and 1)

    private val cur = IntArray(1)

    fun load(s: Int, st: State) {
        val c = cur
        c[0] = offData + u32(offIndex + s * 4).toInt()
        val setID = u16(c[0]); c[0] += 2
        st.isFinal = (u8(c[0]) and 1) != 0; c[0] += 1
        st.setPtr = setOff[setID]
        st.arcCount = u8(st.setPtr)
        val k = varint(c).toInt()
        st.targetCount = k
        for (i in 0 until k) st.targets[i] = (s.toLong() + zigzag(varint(c))).toInt()
        var bits = 0
        while ((1 shl bits) < k) bits++
        st.bits = bits
        st.idxPtr = c[0]
        st.copiesPtr = c[0] + (if (bits > 0) (st.arcCount * bits + 7) / 8 else 0)
    }

    /** Target index for the j-th symbol of this state's label-set. */
    fun targetIndex(st: State, j: Int): Int {
        if (st.bits == 0) return 0
        val bit = j * st.bits
        val w = u64(st.idxPtr + (bit shr 3))
        return ((w ushr (bit and 7)) and ((1L shl st.bits) - 1)).toInt()
    }

    /** The symbol ID at position j of this state's label-set. */
    fun symbolID(st: State, j: Int): Int = u8(st.setPtr + 1 + j)

    fun symbolLength(id: Int): Int = symLen[id]

    /** Appends a symbol's bytes. */
    fun appendSymbol(id: Int, out: ByteBuf) {
        val o = symOff[id]
        for (i in 0 until symLen[id]) out.add(base.get(o + i))
    }

    // MARK: - stepping

    /** Symbol ID matching `len` bytes of `b` from `at`, or -1. */
    internal fun symbolID(b: ByteArray, at: Int, len: Int): Int {
        for (id in byFirstByte[b[at].toInt() and 0xFF]) {
            if (symLen[id] != len) continue
            val o = symOff[id]
            var eq = true
            for (i in 0 until len) if (base.get(o + i) != b[at + i]) { eq = false; break }
            if (eq) return id
        }
        return -1
    }

    /** Follow one symbol; -1 when the automaton has no such arc. */
    fun step(s: Int, b: ByteArray, at: Int, len: Int, st: State): Int {
        val want = symbolID(b, at, len)
        if (want < 0) return -1
        load(s, st)
        for (j in 0 until st.arcCount) if (symbolID(st, j) == want) return st.targets[targetIndex(st, j)]
        return -1
    }

    /** Walk a whole string; -1 if it leaves the language. */
    fun walk(word: String, st: State): Int = walk(word.toByteArray(Charsets.UTF_8), st)

    fun walk(bytes: ByteArray, st: State): Int {
        var s = START_STATE
        var i = 0
        while (i < bytes.size) {
            val len = utf8Len(bytes[i].toInt() and 0xFF)
            if (i + len > bytes.size) return -1
            s = step(s, bytes, i, len, st)
            if (s < 0) return -1
            i += len
        }
        return s
    }

    /** Is this a well-formed Greenlandic word? */
    fun accepts(word: String): Boolean {
        val st = State()
        val s = walk(word, st)
        if (s < 0) return false
        load(s, st)
        return st.isFinal
    }

    // MARK: - weights

    /** One copy of a decoded state: its final weight and, per arc, weight and target copy. */
    class Copy {
        var finalWeight = 0
        val weights = IntArray(256)
        val targetCopies = IntArray(256)
    }

    private fun bits(p: Int, bit: Int, n: Int): Int {
        if (n == 0) return 0
        val w = u64(p + (bit shr 3))
        return ((w ushr (bit and 7)) and ((1L shl n) - 1)).toInt()
    }

    private fun copyBits(s: Int): Int = u8(offCbits + s)

    private val cur2 = IntArray(1)

    fun loadCopy(c: Int, st: State, cp: Copy) {
        val q = cur2
        q[0] = st.copiesPtr
        varint(q)                                   // m
        val l = varint(q).toInt()
        var lbits = 0
        while ((1 shl lbits) < l) lbits++
        val list = q[0]
        for (i in 0 until l) varint(q)              // skip to the records
        val p = q[0]
        var r = (if (st.isFinal) 4 else 0) + lbits
        for (j in 0 until st.arcCount) r += copyBits(st.targets[targetIndex(st, j)])
        var bit = c * r
        cp.finalWeight = 0
        if (st.isFinal) { cp.finalWeight = bits(p, bit, 4); bit += 4 }
        val z = bits(p, bit, lbits); bit += lbits
        q[0] = list
        var id = 0
        for (i in 0..z) id = varint(q).toInt()
        val wv = wvecOff[id] + 1
        for (j in 0 until st.arcCount) {
            val nb = copyBits(st.targets[targetIndex(st, j)])
            cp.weights[j] = u8(wv + j)
            cp.targetCopies[j] = bits(p, bit, nb); bit += nb
        }
    }

    /** The word as automaton symbol IDs, one per character; -1 where a character has no symbol. */
    fun symbolIDs(bytes: ByteArray): IntArray {
        val out = ArrayList<Int>()
        var i = 0
        while (i < bytes.size) {
            val len = minOf(utf8Len(bytes[i].toInt() and 0xFF), bytes.size - i)
            out.add(symbolID(bytes, i, len))
            i += len
        }
        return out.toIntArray()
    }

    /** Result of a weighted walk: state, copy and the prefix's own cost. */
    data class Walk(val state: Int, val copy: Int, val cost: Int)

    /** Walk a prefix tracking copies; null if it is not a possible Greenlandic prefix. */
    fun weightedWalk(bytes: ByteArray, st: State, cp: Copy): Walk? {
        var s = START_STATE; var c = 0; var cost = 0
        var i = 0
        while (i < bytes.size) {
            val len = utf8Len(bytes[i].toInt() and 0xFF)
            if (i + len > bytes.size) return null
            val want = symbolID(bytes, i, len)
            if (want < 0) return null
            load(s, st)
            var arc = -1
            for (j in 0 until st.arcCount) if (symbolID(st, j) == want) { arc = j; break }
            if (arc < 0) return null
            loadCopy(c, st, cp)
            cost += cp.weights[arc]
            c = cp.targetCopies[arc]
            s = st.targets[targetIndex(st, arc)]
            i += len
        }
        return Walk(s, c, cost)
    }
}

class EngineException(message: String) : Exception(message)

/** A small growable byte buffer (no boxing), for building candidate words. */
class ByteBuf(capacity: Int = 32) {
    var data = ByteArray(capacity); private set
    var size = 0; private set
    fun add(b: Byte) {
        if (size == data.size) data = data.copyOf(maxOf(8, size * 2))
        data[size++] = b
    }
    fun addAll(b: ByteArray) { for (x in b) add(x) }
    fun truncate(n: Int) { size = n }
    fun toByteArray(): ByteArray = data.copyOf(size)
}
