import Foundation

/// For the testers' height check: what Allaat was told around an opening of
/// the keyboard, and which height it chose, in a few lines. They show where it
/// guesses wrong on a real iPhone (see ArrivalTracker and RoomAbove). They say
/// nothing about the text.
///
/// The events: "made" (viewDidLoad), "up" (viewWillAppear), "down"
/// (viewWillDisappear), "out" (viewDidDisappear; "out~" with animation),
/// "field" and "no field" (another text field, or none), what the app does
/// ("resign", "active", "background"), and "=" with the height chosen.
public struct OpeningNotes: Sendable {
    /// The events are kept from the opening before on, and at most so many.
    static let most = 20

    private var events: [(at: TimeInterval, what: String)] = []
    private var field: UUID?
    private var openedAt: TimeInterval = 0
    private var stamp = ""
    private var clues = ""
    private var choice = ""
    /// Is there something that hasn't been written down?
    public private(set) var isNew = false
    /// Has this opening been written down before?
    public private(set) var isWritten = false

    public init() {}

    public mutating func note(_ what: String, at now: TimeInterval) {
        events.append((now, what))
        if events.count > Self.most { events.removeFirst(events.count - Self.most) }
    }

    /// The field typed in: only that it changed.
    public mutating func typing(in id: UUID?, at now: TimeInterval) {
        guard id != field else { return }
        field = id
        note(id == nil ? "no field" : "field", at: now)
    }

    /// `clues`: from the tracker, before it is told.
    public mutating func opened(_ clues: String, at now: TimeInterval, on date: Date = Date()) {
        let d = Calendar(identifier: .gregorian).dateComponents([.day, .month, .hour, .minute, .second, .nanosecond], from: date)
        stamp = String(format: "%02d.%02d %02d:%02d:%02d.%d", d.day ?? 0, d.month ?? 0, d.hour ?? 0, d.minute ?? 0,
                       d.second ?? 0, (d.nanosecond ?? 0) / 100_000_000)
        self.clues = clues
        openedAt = now
        choice = ""
        isNew = true
        isWritten = false
        if let before = events.lastIndex(where: { $0.what == "up" }) { events.removeFirst(before) }
        note("up", at: now)
    }

    /// The height chosen, when it opens and each time that changes.
    public mutating func chose(_ room: RoomAbove, _ arrival: ArrivalTracker.Arrival, at now: TimeInterval) {
        let new = "\(room.bar) \(arrival.word)"
        guard new != choice else { return }
        choice = new
        isNew = true
        note("=" + new, at: now)
    }

    /// What to write down. It starts with the time of the opening, which stays
    /// the same when it is written again.
    public mutating func entry(sizes: String) -> String {
        isNew = false
        isWritten = true
        let trail = events.map { Self.seconds($0.at - openedAt) + " " + $0.what }
        return [stamp + "  " + choice, sizes + " · " + clues, trail.joined(separator: "  ")].joined(separator: "\n")
    }

    static func seconds(_ s: TimeInterval) -> String {
        String(format: abs(s) < 10 ? "%+.2f" : abs(s) < 100 ? "%+.1f" : "%+.0f", s)
    }
}

private extension RoomAbove {
    /// The bar as high as it looks on an iPhone held upright. Apple's is 53.
    var bar: Int { 53 - Int(lower) }
}

private extension ArrivalTracker.Arrival {
    var word: String {
        switch self {
        case .switched(.unclear): "switched?"
        case .switched: "switched"
        case .returned: "returned"
        case .perhapsReturned: "returned?"
        case .again: "again"
        case .opened: "opened"
        case .anew: "anew"
        }
    }
}
