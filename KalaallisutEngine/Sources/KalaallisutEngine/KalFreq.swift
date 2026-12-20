import Foundation

/// Corpus word frequencies, sorted so a prefix maps to a contiguous range.
///
/// File layout (little-endian), mirroring `tools/kalfreq.h`:
/// ```
///   magic[8] "KALFRQ01"
///   u32 nwords, u32 bloblen, u32 reserved[2]
///   u32 off[nwords+1]   byte offsets into blob
///   u32 cnt[nwords]     corpus frequency
///   blob                words, sorted bytewise, concatenated
/// ```
public final class KalFreq: @unchecked Sendable {
    private let file: MappedFile
    private let base: UnsafeRawPointer

    public let count: Int
    private let offArr: Int      // byte offset of off[]
    private let cntArr: Int      // byte offset of cnt[]
    private let blob: Int        // byte offset of blob

    public init(path: String) throws {
        self.file = try MappedFile(path: path)
        self.base = file.base
        guard file.count >= 24 else { throw EngineError.malformed("kal.frq too short") }
        let magic = UnsafeRawBufferPointer(start: base, count: 8)
        guard magic.elementsEqual(Array("KALFRQ01".utf8)) else {
            throw EngineError.malformed("bad magic in kal.frq")
        }
        count = Int(base.u32(8))
        let bloblen = Int(base.u32(12))
        offArr = 24
        cntArr = offArr + (count + 1) * 4
        blob   = cntArr + count * 4
        guard blob + bloblen <= file.count else {
            throw EngineError.malformed("kal.frq truncated")
        }
    }

    @inline(__always) public func wordOffset(_ i: Int) -> Int { Int(base.u32(offArr + i * 4)) }
    @inline(__always) public func wordLength(_ i: Int) -> Int { wordOffset(i + 1) - wordOffset(i) }
    @inline(__always) public func frequency(_ i: Int) -> UInt32 { base.u32(cntArr + i * 4) }
    @inline(__always) public func wordBytes(_ i: Int) -> UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(start: base + blob + wordOffset(i), count: wordLength(i))
    }
    public func word(_ i: Int) -> String {
        String(decoding: wordBytes(i), as: UTF8.self)
    }

    /// memcmp-style comparison of entry `i` against a prefix. A word shorter
    /// than the prefix but otherwise equal sorts *before* it.
    @inline(__always)
    private func compare(_ i: Int, _ p: UnsafeRawPointer, _ pl: Int) -> Int {
        let L = wordLength(i)
        let n = min(L, pl)
        let c = memcmp(base + blob + wordOffset(i), p, n)
        if c != 0 { return Int(c) }
        return L < pl ? -1 : 0
    }

    /// Index of the first word >= prefix.
    public func lowerBound(_ p: UnsafeRawPointer, _ pl: Int) -> Int {
        var lo = 0, hi = count
        while lo < hi {
            let m = lo + (hi - lo) / 2
            if compare(m, p, pl) < 0 { lo = m + 1 } else { hi = m }
        }
        return lo
    }

    /// Exact-match id of a word, or nil.
    public func wordID(_ bytes: [UInt8]) -> Int? {
        bytes.withUnsafeBytes { raw -> Int? in
            guard let p = raw.baseAddress, !bytes.isEmpty else { return nil }
            let i = lowerBound(p, bytes.count)
            guard i < count, wordLength(i) == bytes.count,
                  memcmp(base + blob + wordOffset(i), p, bytes.count) == 0 else { return nil }
            return i
        }
    }

    /// Range of entries starting with `prefix`.
    public func range(prefix: [UInt8]) -> Range<Int> {
        prefix.withUnsafeBytes { raw -> Range<Int> in
            guard let p = raw.baseAddress, !prefix.isEmpty else { return 0..<0 }
            let lo = lowerBound(p, prefix.count)
            var hi = lo
            while hi < count {
                let L = wordLength(hi)
                if L < prefix.count { break }
                if memcmp(base + blob + wordOffset(hi), p, prefix.count) != 0 { break }
                hi += 1
            }
            return lo..<hi
        }
    }
}
