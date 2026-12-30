/// Where the delete slider stops: one word further back at each step.
public enum DeleteSteps {
    /// How many characters to delete from the end of `text` for 0, 1, 2 …
    /// words. A word takes the punctuation after it and the space before it
    /// along ("See you Friday" → "See you"), but not a line break before it.
    /// The last stop is the whole text.
    public static func stops(in text: [Character]) -> [Int] {
        var out = [0]
        var i = text.count
        while i > 0 {
            while i > 0, !isWord(text[i - 1]) { i -= 1 }
            while i > 0, isWord(text[i - 1]) { i -= 1 }
            // opening quotes and brackets belong to the word
            while i > 0, text[i - 1].isPunctuation, i == 1 || text[i - 2].isWhitespace { i -= 1 }
            while i > 0, text[i - 1].isWhitespace, !text[i - 1].isNewline { i -= 1 }
            // what is left is only spaces or punctuation: take it too
            if !text[..<i].contains(where: isWord) { i = 0 }
            out.append(text.count - i)
        }
        return out
    }

    /// Whether deleting `count` characters leaves only whole sentences.
    public static func endsSentence(_ text: [Character], deleting count: Int) -> Bool {
        guard let c = text.dropLast(count).last else { return true }
        return c.isNewline || ".!?…".contains(c)
    }

    private static func isWord(_ c: Character) -> Bool { !c.isWhitespace && !c.isPunctuation }
}
