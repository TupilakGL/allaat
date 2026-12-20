import Foundation

/// The Kalaallisut surface automaton — every well-formed Greenlandic word form.
///
/// Compiled from Oqaasileriffik's Kukkuniiaat foma transducer. Because the
/// language is polysynthetic the automaton is cyclic and its language infinite,
/// so this cannot be replaced by a word list.
///
/// Every word also carries a morphological *cost* — how it is built, from the
/// analyser's own analyses: a lexicalised stem in its citation form is 0, each
/// inflection or derivation adds to it. Completions are ranked by that cost.
///
/// File layout (little-endian), mirroring `tools/kaldfa.h` and
/// `tools/build_wkaldfa.c`:
/// ```
///   magic[8] "KALDFA03"
///   u32 nstates, nsets, nsym, nwvecs, wbits, reserved
///   u64 offSym, offSets, offDist, offCbits, offWvec, offIndex, offData
///   symbols : nsym  * (u8 len, bytes)
///   sets    : nsets * (u8 n, n * u8 symbolID)      ascending
///   dist    : nstates * u8    bytes to nearest final state (255 = unreachable)
///   cbits   : nstates * u8    width of a copy index at this state
///   wvecs   : nwvecs * (u8 n, n * u8 weight)
///   index   : nstates * u32                        byte offset into data
///   data    : per state: u16 setID, u8 flags(bit0=final), varint k,
///             k * varint zigzag delta target, packed ceil(log2 k)-bit indices,
///             varint m, varint L, L * varint wvec id, m copy records
/// ```
/// The plain automaton — states, arcs, finality — is what acceptance and
/// stepping use. Ranking tracks a *copy* of each state as well: copies differ
/// only in the weights ahead of them. A copy record holds its final weight,
/// which of the state's weight vectors it uses, and per arc the copy reached
/// at the target. Weights are pushed, so the cost of a completion is the sum
/// of the weights after the prefix.
public final class KalDFA: @unchecked Sendable {
    private let file: MappedFile
    private let base: UnsafeRawPointer

    public let stateCount: Int
    public let setCount: Int
    public let symbolCount: Int

    private let offIndex: Int
    private let offData: Int
    private let offDist: Int
    private let offCbits: Int
    /// weight-vector id -> byte offset of its count byte
    private let wvecOff: [Int32]

    /// symbolID -> (byteOffset, length) into the mapped symbol table
    private let symOff: [Int32]
    private let symLen: [UInt8]
    /// setID -> byte offset of that set's count byte
    private let setOff: [Int32]

    /// First byte of a symbol -> candidate IDs. Symbols are mostly single
    /// bytes, so this turns symbol lookup into a tiny scan instead of a walk
    /// over all 134 entries.
    private let byFirstByte: [[UInt8]]

    public static let startState: Int32 = 0

    public init(path: String) throws {
        self.file = try MappedFile(path: path)
        self.base = file.base
        guard file.count >= 56 else { throw EngineError.malformed("kal.dfa too short") }
        let magic = UnsafeRawBufferPointer(start: base, count: 8)
        guard magic.elementsEqual(Array("KALDFA03".utf8)) else {
            throw EngineError.malformed("bad magic in kal.dfa (expected KALDFA03)")
        }
        guard file.count >= 88 else { throw EngineError.malformed("kal.dfa too short") }
        stateCount  = Int(base.u32(8))
        setCount    = Int(base.u32(12))
        symbolCount = Int(base.u32(16))
        let wvecCount = Int(base.u32(20))
        let offSym  = Int(base.u64(32))
        let offSets = Int(base.u64(40))
        offDist     = Int(base.u64(48))
        offCbits    = Int(base.u64(56))
        let offWvec = Int(base.u64(64))
        offIndex    = Int(base.u64(72))
        offData     = Int(base.u64(80))
        guard offData <= file.count, symbolCount <= 256, setCount <= 65536,
              offDist + stateCount <= file.count, offCbits + stateCount <= file.count else {
            throw EngineError.malformed("header offsets out of range")
        }

        var so = [Int32](repeating: 0, count: symbolCount)
        var sl = [UInt8](repeating: 0, count: symbolCount)
        var buckets = [[UInt8]](repeating: [], count: 256)
        var p = offSym
        for i in 0..<symbolCount {
            let len = base.u8(p); p += 1
            so[i] = Int32(p); sl[i] = len
            buckets[Int(base.u8(p))].append(UInt8(i))
            p += Int(len)
        }
        symOff = so; symLen = sl; byFirstByte = buckets

        var eo = [Int32](repeating: 0, count: setCount)
        p = offSets
        for i in 0..<setCount {
            eo[i] = Int32(p)
            p += 1 + Int(base.u8(p))
        }
        setOff = eo

        var wo = [Int32](repeating: 0, count: wvecCount)
        p = offWvec
        for i in 0..<wvecCount {
            wo[i] = Int32(p)
            p += 1 + Int(base.u8(p))
        }
        wvecOff = wo
    }

    /// Bytes from this state to the nearest final state; 255 means unreachable.
    ///
    /// Fanout is ~27, so a blind walk to depth 7 is exponential (531k nodes at
    /// depth 4 alone). This makes completion exact: a branch is entered only
    /// when it can still reach a final state inside the remaining budget.
    @inline(__always)
    public func distanceToFinal(_ s: Int32) -> Int { Int(base.u8(offDist + Int(s))) }

    // MARK: - state decoding

    /// A decoded state. `targets` is filled in place so stepping allocates nothing.
    public struct State {
        public var isFinal: Bool = false
        public var arcCount: Int = 0        // symbols in this state's label-set
        var setPtr: Int = 0                 // offset of the set's count byte
        var bits: Int = 0                   // width of a packed target index
        var idxPtr: Int = 0                 // offset of the packed index block
        var copiesPtr: Int = 0              // offset of varint m (copy records follow)
        var targetCount: Int = 0
        var targets = [Int32](repeating: 0, count: 256)
    }

    @inline(__always)
    private func varint(_ p: inout Int) -> UInt64 {
        var v: UInt64 = 0, shift: UInt64 = 0
        while true {
            let b = base.u8(p); p += 1
            v |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { break }
            shift += 7
        }
        return v
    }
    @inline(__always)
    private func zigzag(_ z: UInt64) -> Int64 { Int64(z >> 1) ^ -Int64(z & 1) }

    public func load(state s: Int32, into st: inout State) {
        var p = offData + Int(base.u32(offIndex + Int(s) * 4))
        let setID = Int(base.u16(p)); p += 2
        st.isFinal = (base.u8(p) & 1) != 0; p += 1
        st.setPtr = Int(setOff[setID])
        st.arcCount = Int(base.u8(st.setPtr))
        let k = Int(varint(&p))
        st.targetCount = k
        st.targets.withUnsafeMutableBufferPointer { buf in
            for i in 0..<k {
                buf[i] = Int32(Int64(s) &+ zigzag(varint(&p)))
            }
        }
        var bits = 0
        while (1 << bits) < k { bits += 1 }
        st.bits = bits
        st.idxPtr = p
        st.copiesPtr = p + (bits > 0 ? (st.arcCount * bits + 7) / 8 : 0)
    }

    /// Target index for the j-th symbol of this state's label-set.
    @inline(__always)
    public func targetIndex(_ st: State, _ j: Int) -> Int {
        guard st.bits > 0 else { return 0 }
        let bit = j * st.bits
        let w = base.u64(st.idxPtr + (bit >> 3))
        return Int((w >> UInt64(bit & 7)) & ((1 << UInt64(st.bits)) - 1))
    }

    /// The symbol ID at position j of this state's label-set.
    @inline(__always)
    public func symbolID(_ st: State, _ j: Int) -> UInt8 {
        base.u8(st.setPtr + 1 + j)
    }

    /// Bytes of a symbol, for appending to a candidate string.
    @inline(__always)
    public func symbolBytes(_ id: UInt8) -> UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(start: base + Int(symOff[Int(id)]), count: Int(symLen[Int(id)]))
    }

    // MARK: - stepping

    /// Symbol ID matching the UTF-8 sequence at `p` of length `len`, if any.
    @inline(__always)
    private func symbolID(matching p: UnsafeRawPointer, _ len: Int) -> UInt8? {
        for id in byFirstByte[Int(p.u8(0))] {
            let i = Int(id)
            guard Int(symLen[i]) == len else { continue }
            if memcmp(base + Int(symOff[i]), p, len) == 0 { return id }
        }
        return nil
    }

    /// Follow one symbol. Returns nil when the automaton has no such arc,
    /// which means the prefix is not a possible Greenlandic word.
    public func step(_ s: Int32, bytes p: UnsafeRawPointer, length: Int, scratch st: inout State) -> Int32? {
        guard let want = symbolID(matching: p, length) else { return nil }
        load(state: s, into: &st)
        for j in 0..<st.arcCount where symbolID(st, j) == want {
            return st.targets[targetIndex(st, j)]
        }
        return nil
    }

    /// Walk a whole string; nil if it leaves the language.
    public func walk(_ word: String, scratch st: inout State) -> Int32? {
        var s = KalDFA.startState
        var ok = true
        let bytes = Array(word.utf8)
        bytes.withUnsafeBytes { raw in
            guard let start = raw.baseAddress else { return }
            var i = 0
            while i < raw.count {
                let c = raw[i]
                let len = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 1
                guard i + len <= raw.count,
                      let next = step(s, bytes: start + i, length: len, scratch: &st) else {
                    ok = false; return
                }
                s = next
                i += len
            }
        }
        return ok ? s : nil
    }

    /// Is this a well-formed Greenlandic word?
    public func accepts(_ word: String) -> Bool {
        var st = State()
        guard let s = walk(word, scratch: &st) else { return false }
        load(state: s, into: &st)
        return st.isFinal
    }

    // MARK: - weights

    /// One copy of a decoded state: its final weight and, per arc in label
    /// order, the arc's weight and the copy reached at the target.
    public struct Copy {
        public var finalWeight: Int = 0
        public var weights = [UInt8](repeating: 0, count: 256)
        public var targetCopies = [UInt16](repeating: 0, count: 256)
    }

    @inline(__always)
    private func bits(_ p: Int, _ bit: Int, _ n: Int) -> Int {
        guard n > 0 else { return 0 }
        let w = base.u64(p + (bit >> 3))
        return Int((w >> UInt64(bit & 7)) & ((1 << UInt64(n)) - 1))
    }

    /// Bits of a copy index at state `s`.
    @inline(__always)
    private func copyBits(_ s: Int32) -> Int { Int(base.u8(offCbits + Int(s))) }

    public func load(copy c: Int, of st: State, into cp: inout Copy) {
        var p = st.copiesPtr
        _ = varint(&p)                                  // m
        let L = Int(varint(&p))
        var lbits = 0
        while (1 << lbits) < L { lbits += 1 }
        let list = p
        for _ in 0..<L { _ = varint(&p) }               // skip to the records
        var R = (st.isFinal ? 4 : 0) + lbits
        for j in 0..<st.arcCount { R += copyBits(st.targets[targetIndex(st, j)]) }
        var bit = c * R
        cp.finalWeight = 0
        if st.isFinal { cp.finalWeight = bits(p, bit, 4); bit += 4 }
        let z = bits(p, bit, lbits); bit += lbits
        var q = list
        var id = 0
        for _ in 0...z { id = Int(varint(&q)) }
        let wv = Int(wvecOff[id]) + 1
        for j in 0..<st.arcCount {
            let nb = copyBits(st.targets[targetIndex(st, j)])
            cp.weights[j] = base.u8(wv + j)
            cp.targetCopies[j] = UInt16(bits(p, bit, nb)); bit += nb
        }
    }

    /// A position in the weighted automaton: a state and which copy of it.
    public struct WeightedState: Equatable {
        public var state: Int32
        public var copy: Int
    }

    /// The word as automaton symbol IDs, one per character; -1 where a
    /// character has no symbol (it can then only be matched by an edit).
    public func symbolIDs(_ bytes: [UInt8]) -> [Int] {
        var out: [Int] = []
        bytes.withUnsafeBytes { raw in
            guard let start = raw.baseAddress else { return }
            var i = 0
            while i < raw.count {
                let b = raw[i]
                let len = min(b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1, raw.count - i)
                out.append(symbolID(matching: start + i, len).map(Int.init) ?? -1)
                i += len
            }
        }
        return out
    }

    /// Walk a prefix tracking copies. Returns the position and the prefix's
    /// own cost, or nil if it is not a possible Greenlandic prefix.
    public func weightedWalk(_ bytes: [UInt8], scratch st: inout State,
                             copy cp: inout Copy) -> (WeightedState, Int)? {
        var s = KalDFA.startState, c = 0, cost = 0
        var ok = true
        bytes.withUnsafeBytes { raw in
            guard let start = raw.baseAddress else { return }
            var i = 0
            while i < raw.count {
                let b = raw[i]
                let len = b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1
                guard i + len <= raw.count, let want = symbolID(matching: start + i, len) else { ok = false; return }
                load(state: s, into: &st)
                var arc = -1
                for j in 0..<st.arcCount where symbolID(st, j) == want { arc = j; break }
                guard arc >= 0 else { ok = false; return }
                load(copy: c, of: st, into: &cp)
                cost += Int(cp.weights[arc])
                c = Int(cp.targetCopies[arc])
                s = st.targets[targetIndex(st, arc)]
                i += len
            }
        }
        return ok ? (WeightedState(state: s, copy: c), cost) : nil
    }
}
