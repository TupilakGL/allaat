import XCTest
@testable import KalaallisutEngine

final class ClipboardHistoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func texts(_ h: ClipboardHistory, _ now: Date) -> [String] { h.items(now: now).map(\.text) }

    func testNewestFirstWithoutRepeats() {
        let h = ClipboardHistory(url: nil)
        h.add("aluu", now: t0); h.add("qujanaq", now: t0 + 1); h.add("aluu", now: t0 + 2)
        XCTAssertEqual(texts(h, t0 + 3), ["aluu", "qujanaq"])
    }

    func testCapacityBlankAndTooLong() {
        let h = ClipboardHistory(url: nil)
        for i in 0..<30 { h.add("\(i)", now: t0) }
        XCTAssertEqual(h.items(now: t0).count, ClipboardHistory.capacity)
        XCTAssertEqual(h.items(now: t0).first?.text, "29")
        h.add("  \n", now: t0)
        h.add(String(repeating: "a", count: ClipboardHistory.maxLength + 1), now: t0)
        XCTAssertEqual(h.items(now: t0).first?.text, "29")
    }

    func testForgottenAfterADay() {
        let h = ClipboardHistory(url: nil)
        h.add("old", now: t0); h.add("new", now: t0 + 3600)
        XCTAssertEqual(texts(h, t0 + ClipboardHistory.keepFor), ["new"])
    }

    func testStoredRemovedAndErased() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let h = ClipboardHistory(url: url)
        h.add("a", now: t0); h.add("b", now: t0)
        XCTAssertEqual(texts(ClipboardHistory(url: url), t0), ["b", "a"])
        h.remove("b")
        XCTAssertEqual(texts(ClipboardHistory(url: url), t0), ["a"])
        // an expired text leaves the file too
        XCTAssertEqual(texts(ClipboardHistory(url: url), t0 + ClipboardHistory.keepFor), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        h.add("c", now: t0); h.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
