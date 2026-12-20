import Foundation

/// A read-only memory-mapped file.
///
/// The keyboard extension maps both data files rather than loading them: the
/// pages stay clean and file-backed, so the kernel can evict them under memory
/// pressure instead of the extension being killed.
public final class MappedFile: @unchecked Sendable {
    public let base: UnsafeRawPointer
    public let count: Int
    private let rawBase: UnsafeMutableRawPointer

    public init(path: String) throws {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { throw EngineError.cannotOpen(path, errno) }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else { throw EngineError.cannotOpen(path, errno) }
        let size = Int(st.st_size)
        guard size > 0 else { throw EngineError.malformed("empty file: \(path)") }

        guard let p = mmap(nil, size, PROT_READ, MAP_PRIVATE, fd, 0),
              p != MAP_FAILED else { throw EngineError.cannotOpen(path, errno) }

        // Access is scattered across the automaton, so the kernel's default
        // read-ahead is counterproductive.
        madvise(p, size, MADV_RANDOM)

        self.rawBase = p
        self.base = UnsafeRawPointer(p)
        self.count = size
    }

    deinit { munmap(rawBase, count) }
}

public enum EngineError: Error, CustomStringConvertible {
    case cannotOpen(String, Int32)
    case malformed(String)

    public var description: String {
        switch self {
        case .cannotOpen(let p, let e): return "cannot open \(p): \(String(cString: strerror(e)))"
        case .malformed(let m):         return "malformed data: \(m)"
        }
    }
}

extension UnsafeRawPointer {
    /// Unaligned loads — every offset in these formats is byte-packed.
    @inline(__always) func u8 (_ o: Int) -> UInt8  { loadUnaligned(fromByteOffset: o, as: UInt8.self) }
    @inline(__always) func u16(_ o: Int) -> UInt16 { UInt16(littleEndian: loadUnaligned(fromByteOffset: o, as: UInt16.self)) }
    @inline(__always) func u32(_ o: Int) -> UInt32 { UInt32(littleEndian: loadUnaligned(fromByteOffset: o, as: UInt32.self)) }
    @inline(__always) func u64(_ o: Int) -> UInt64 { UInt64(littleEndian: loadUnaligned(fromByteOffset: o, as: UInt64.self)) }
}
