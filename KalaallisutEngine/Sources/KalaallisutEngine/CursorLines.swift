/// Up and down for the space-bar trackpad.
///
/// A third-party keyboard can only move the cursor by characters
/// (`adjustTextPosition`) and cannot see how the app lays its text out, so
/// a line up or down is worked out here from the text around the cursor:
/// hard line breaks are real lines, and a long paragraph is wrapped the way a
/// text field would wrap it, at word boundaries every `width` characters (an
/// estimate, as the app's font and field width are unknown). The cursor goes
/// to the same column on the line above or below, as in any text editor.
public enum CursorLines {
    /// A line of `text`: `start..<end` in characters, without its line break.
    public struct Line: Equatable { public let start: Int, end: Int }

    /// The lines of `text`, wrapped at word boundaries every `width`
    /// characters; a word longer than a line is broken where it reaches the
    /// edge.
    public static func lines(_ text: [Character], width: Int) -> [Line] {
        let w = max(width, 4)
        var out: [Line] = []
        var start = 0
        while true {
            let paraEnd = text[start...].firstIndex(of: "\n") ?? text.count
            var s = start
            while paraEnd - s > w {
                // break after the last space that keeps the line within w
                var cut = s + w
                if let sp = text[s..<(s + w + 1)].lastIndex(of: " "), sp > s { cut = sp + 1 }
                out.append(Line(start: s, end: cut))
                s = cut
            }
            out.append(Line(start: s, end: paraEnd))
            if paraEnd >= text.count { return out }
            start = paraEnd + 1
        }
    }

    /// The index of the line the cursor at `pos` is on. At a wrap point the
    /// cursor belongs to the line that starts there, as in a text view.
    public static func lineIndex(of pos: Int, in lines: [Line]) -> Int {
        for (i, l) in lines.enumerated() where pos >= l.start && pos <= l.end {
            if pos == l.end, i + 1 < lines.count, lines[i + 1].start == pos { continue }
            return i
        }
        return lines.count - 1
    }

    /// Where the cursor goes when moved `by` lines (−1 up, +1 down) from
    /// `pos` in `text`, keeping `column` (the column it started from, so
    /// passing a short line does not lose it). Nil at the first or last line.
    public static func move(_ text: [Character], from pos: Int, by delta: Int,
                            column: Int, width: Int) -> Int? {
        let ls = lines(text, width: width)
        let i = lineIndex(of: pos, in: ls) + delta
        guard ls.indices.contains(i) else { return nil }
        let l = ls[i]
        // A wrapped line ends where the next one starts; stay before its
        // trailing space so the cursor does not drop to the next line.
        let wraps = i + 1 < ls.count && ls[i + 1].start == l.end
        let last = wraps ? max(l.start, l.end - 1) : l.end
        return min(l.start + column, last)
    }
}
