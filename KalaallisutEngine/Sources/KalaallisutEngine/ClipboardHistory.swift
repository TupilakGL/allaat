import Foundation

/// Texts copied or pasted with the keyboard's clipboard key, newest first.
///
/// Privacy, by construction:
///   - a text gets here only when the user acts: copies or pastes with the
///     key, or opens the history. The keyboard never watches the
///     clipboard;
///   - it lives in the keyboard's own storage, is left out of backups and is
///     never transmitted (the extension has no network code at all);
///   - a text is forgotten a few minutes after it was copied or pasted
///     (`keepFor`), and the user can remove one or all of them there, or
///     switch the key off.
public final class ClipboardHistory {
    public struct Item: Codable, Equatable, Sendable {
        public let text: String
        public let date: Date
    }

    public static let capacity = 20
    /// How long a text is kept: 1 or 3 minutes, the user's choice.
    public var keepFor: TimeInterval = 3 * 60
    /// Longer texts can still be pasted, they are just not kept: the
    /// keyboard's memory budget is small.
    public static let maxLength = 20_000

    private let url: URL?
    private var stored: [Item] = []

    /// `url`: where the history is kept; nil keeps it in memory only.
    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([Item].self, from: data) { stored = list }
    }

    /// The keyboard's own file for it.
    public static func defaultURL() -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("clipboard.json")
    }

    /// What is still kept at `now`, newest first. Expired texts are erased
    /// from storage too, not just hidden.
    public func items(now: Date = Date()) -> [Item] {
        // abs: a clock set back must not keep a text longer
        let fresh = stored.filter { abs(now.timeIntervalSince($0.date)) < keepFor }
        if fresh.count != stored.count { stored = fresh; save() }
        return fresh
    }

    /// Puts `text` first; a text already there moves up instead of repeating.
    public func add(_ text: String, now: Date = Date()) {
        guard text.count <= Self.maxLength,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let rest = items(now: now).filter { $0.text != text }
        stored = Array(([Item(text: text, date: now)] + rest).prefix(Self.capacity))
        save()
    }

    /// When the next text runs out; nil when nothing is kept.
    public var nextExpiry: Date? { stored.map(\.date).min()?.addingTimeInterval(keepFor) }

    public func remove(_ text: String) {
        stored.removeAll { $0.text == text }
        save()
    }

    public func clear() {
        stored = []
        save()
    }

    private func save() {
        guard var url else { return }
        guard !stored.isEmpty else { try? FileManager.default.removeItem(at: url); return }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? url.setResourceValues(v)
    }
}
