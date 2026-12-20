import Foundation

/// Next-word bigrams, mmap-able beside `kal.dfa` / `kal.frq`.
///
/// File layout (little-endian), mirroring `tools/kalbigram.h`:
/// ```
///   magic[8] "KALBG001"
///   u32 nleft, u32 npairs, u32 reserved[2]
///   u32 leftID[nleft]        word ids into kal.frq, sorted ascending
///   u32 off[nleft+1]         pair ranges per left word
///   pairs: (u32 rightID, u32 count)  count desc, then right word bytes asc
/// ```
/// Word ids reference the kal.frq table, so this file is only valid against
/// the exact kal.frq it was built with.
public final class KalBigram: @unchecked Sendable {
    private let file: MappedFile
    private let base: UnsafeRawPointer

    public let leftCount: Int
    public let pairCount: Int
    private let leftArr: Int      // byte offsets
    private let offArr: Int
    private let pairsArr: Int

    public init(path: String) throws {
        self.file = try MappedFile(path: path)
        self.base = file.base
        guard file.count >= 24 else { throw EngineError.malformed("kal.bg too short") }
        let magic = UnsafeRawBufferPointer(start: base, count: 8)
        guard magic.elementsEqual(Array("KALBG001".utf8)) else {
            throw EngineError.malformed("bad magic in kal.bg")
        }
        leftCount = Int(base.u32(8))
        pairCount = Int(base.u32(12))
        leftArr  = 24
        offArr   = leftArr + leftCount * 4
        pairsArr = offArr + (leftCount + 1) * 4
        guard pairsArr + pairCount * 8 <= file.count else {
            throw EngineError.malformed("kal.bg truncated")
        }
    }

    @inline(__always) private func left(_ i: Int) -> UInt32 { base.u32(leftArr + i * 4) }
    @inline(__always) private func off(_ i: Int) -> Int { Int(base.u32(offArr + i * 4)) }

    /// Continuations of the word with this kal.frq id: (rightID, count),
    /// best first.
    public func pairs(after wordID: UInt32) -> [(right: UInt32, count: UInt32)] {
        var lo = 0, hi = leftCount
        while lo < hi {
            let m = lo + (hi - lo) / 2
            if left(m) < wordID { lo = m + 1 } else { hi = m }
        }
        guard lo < leftCount, left(lo) == wordID else { return [] }
        return (off(lo)..<off(lo + 1)).map {
            (base.u32(pairsArr + $0 * 8), base.u32(pairsArr + $0 * 8 + 4))
        }
    }
}
