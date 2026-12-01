import Foundation

public struct HighlightMatch: Equatable, Sendable {
    public let offset: Int
    /// True when the same text appears more than once and nothing settled which.
    public let ambiguous: Bool
}

/// Finds a highlight inside the text of the page it came from.
///
/// The app tells Rawi the highlighted text, and sometimes where it sits. When it
/// says where, that wins; otherwise the first match does, and the player says so,
/// because reading from the wrong "Repeat me." without a word is the failure that
/// teaches people to distrust a read-aloud.
public enum HighlightLocator {
    public static func locate(_ highlight: String, in page: String, hint: Int?) -> HighlightMatch? {
        let needle = Array(highlight.trimmingCharacters(in: .whitespacesAndNewlines))
        let hay = Array(page)
        guard !needle.isEmpty, needle.count <= hay.count else { return nil }

        var hits: [Int] = []
        var i = 0
        while i + needle.count <= hay.count {
            if hay[i] == needle[0], Array(hay[i..<(i + needle.count)]) == needle { hits.append(i) }
            i += 1
        }
        guard let first = hits.first else { return nil }
        if let hint, hits.contains(hint) {
            return HighlightMatch(offset: hint, ambiguous: false)
        }
        return HighlightMatch(offset: first, ambiguous: hits.count > 1)
    }
}
