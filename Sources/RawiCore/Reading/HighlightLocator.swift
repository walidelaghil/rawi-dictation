import Foundation

public struct HighlightMatch: Equatable, Sendable {
    /// Where the match starts in the page, in `Character` offsets.
    public let offset: Int
    /// Where it ends (exclusive), in the page's own `Character` offsets.
    public let end: Int
    /// True when the same text appears more than once and nothing settled which.
    public let ambiguous: Bool

    public init(offset: Int, end: Int, ambiguous: Bool) {
        self.offset = offset; self.end = end; self.ambiguous = ambiguous
    }
}

/// Finds a highlight inside the text of the page it came from.
///
/// The app tells Rawi the highlighted text, and sometimes where it sits. When it
/// says where, that wins; otherwise the first match does, and the player says so,
/// because reading from the wrong "Repeat me." without a word is the failure that
/// teaches people to distrust a read-aloud.
///
/// Whitespace is compared loosely: a run of spaces, line breaks or non-breaking
/// spaces on either side matches any other run, because a copied highlight and
/// the page's text often disagree about them. Offsets still point into the page
/// as it was given. Letters, including Arabic harakat, must match exactly.
public enum HighlightLocator {
    public static func locate(_ highlight: String, in page: String, hint: Int?) -> HighlightMatch? {
        let needle = collapse(Array(highlight.trimmingCharacters(in: .whitespacesAndNewlines))).chars
        let hay = collapse(Array(page))
        guard !needle.isEmpty, needle.count <= hay.chars.count else { return nil }

        var hits: [Int] = []
        var i = 0
        while i + needle.count <= hay.chars.count {
            if hay.chars[i] == needle[0], Array(hay.chars[i..<(i + needle.count)]) == needle { hits.append(i) }
            i += 1
        }
        guard let first = hits.first else { return nil }
        func match(_ hit: Int, ambiguous: Bool) -> HighlightMatch {
            HighlightMatch(offset: hay.starts[hit], end: hay.ends[hit + needle.count - 1], ambiguous: ambiguous)
        }
        if let hint, let hit = hits.first(where: { hay.starts[$0] == hint }) {
            return match(hit, ambiguous: false)
        }
        return match(first, ambiguous: hits.count > 1)
    }

    /// Each whitespace run becomes one space; `starts`/`ends` map every kept
    /// character back to its span in the original.
    private static func collapse(_ chars: [Character]) -> (chars: [Character], starts: [Int], ends: [Int]) {
        var out: [Character] = [], starts: [Int] = [], ends: [Int] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            if chars[i].isWhitespace {
                var j = i
                while j < chars.count, chars[j].isWhitespace { j += 1 }
                out.append(" "); starts.append(i); ends.append(j)
                i = j
            } else {
                out.append(chars[i]); starts.append(i); ends.append(i + 1)
                i += 1
            }
        }
        return (out, starts, ends)
    }
}
