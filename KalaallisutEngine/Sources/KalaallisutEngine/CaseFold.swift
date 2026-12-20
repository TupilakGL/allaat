import Foundation

/// First-character case folding, mirroring `tools/kalcase.h`.
///
/// The keyboard auto-capitalises sentence starts, so the typed prefix and the
/// corpus form of a word routinely differ in exactly the first letter. The
/// fold covers what Greenlandic text uses — A–Z and the Danish Æ Ø Å — and
/// never changes byte length, so a display form can be built by overwriting
/// the first character in place.
enum CaseFold {
    static func firstLen(_ b: [UInt8]) -> Int {
        guard let c = b.first else { return 0 }
        return c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 1
    }
    static func isUpperFirst(_ b: [UInt8]) -> Bool {
        guard let a = b.first else { return false }
        if a >= 0x41 && a <= 0x5A { return true }                       // A-Z
        if a == 0xC3 && b.count > 1 { return [0x86, 0x98, 0x85].contains(b[1]) } // Æ Ø Å
        return false
    }
    /// The whole byte string with its first character case-swapped, or nil
    /// when the first character is outside the folding set.
    static func variantFirst(_ b: [UInt8], toLower: Bool) -> [UInt8]? {
        guard let a = b.first else { return nil }
        var out = b
        if toLower {
            if a >= 0x41 && a <= 0x5A { out[0] = a + 0x20; return out }
            if a == 0xC3 && b.count > 1 && [0x86, 0x98, 0x85].contains(b[1]) {
                out[1] = b[1] + 0x20; return out
            }
        } else {
            if a >= 0x61 && a <= 0x7A { out[0] = a - 0x20; return out }
            if a == 0xC3 && b.count > 1 && [0xA6, 0xB8, 0xA5].contains(b[1]) {
                out[1] = b[1] - 0x20; return out
            }
        }
        return nil
    }
    /// `s` with its first character lowercased / uppercased (unchanged when
    /// it is outside the folding set).
    static func lowerFirst(_ s: String) -> String {
        variantFirst(Array(s.utf8), toLower: true).map { String(decoding: $0, as: UTF8.self) } ?? s
    }
    static func upperFirst(_ s: String) -> String {
        variantFirst(Array(s.utf8), toLower: false).map { String(decoding: $0, as: UTF8.self) } ?? s
    }
    /// `word` with its first character replaced by `first`'s first character.
    static func recap(_ word: [UInt8], to first: [UInt8]) -> [UInt8] {
        let n = firstLen(first)
        guard word.count >= n else { return word }
        var out = word
        for i in 0..<n { out[i] = first[i] }
        return out
    }
}
