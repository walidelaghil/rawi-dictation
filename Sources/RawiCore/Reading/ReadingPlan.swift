import Foundation

public enum ReadingLanguage: String, Sendable, Equatable, Codable {
    case english, arabic
}

public struct ReadingSentence: Equatable, Sendable {
    public let text: String
    public let paragraph: Int
    /// `Character` offsets into the text the plan was made from.
    public let range: Range<Int>
}

/// A page, cut into the pieces Rawi reads one at a time.
///
/// Pure on purpose: where a read starts, what skip does and what the panel lists
/// are all decisions about this array, and they are testable without a speaker.
public struct ReadingPlan: Equatable, Sendable {
    public let language: ReadingLanguage
    public let sentences: [ReadingSentence]

    private static let terminators: Set<Character> = [".", "!", "?", "؟", "…", "۔", "؛"]
    private static let closers: Set<Character> = ["\"", "'", ")", "]", "”", "’", "»"]

    public var paragraphCount: Int { (sentences.last?.paragraph ?? -1) + 1 }

    public func firstSentence(ofParagraph p: Int) -> Int? {
        sentences.firstIndex { $0.paragraph == p }
    }

    /// The sentence a character offset falls in, or the next one when the offset
    /// sits in the space between two. Nil past the end.
    public func sentenceIndex(atOrAfter offset: Int) -> Int? {
        sentences.firstIndex { $0.range.upperBound > offset }
    }

    public static func make(text: String) -> ReadingPlan {
        let chars = Array(text)
        var sentences: [ReadingSentence] = []
        var paragraph = 0
        var start = 0

        func flush(end: Int) {
            var s = start, e = end
            while s < e, chars[s].isWhitespace { s += 1 }
            while e > s, chars[e - 1].isWhitespace { e -= 1 }
            if s < e {
                sentences.append(ReadingSentence(text: String(chars[s..<e]),
                                                 paragraph: paragraph, range: s..<e))
            }
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isNewline {
                flush(end: i)
                start = i + 1
                if let last = sentences.last, last.paragraph == paragraph { paragraph += 1 }
                i += 1
                continue
            }
            if terminators.contains(ch) {
                var j = i + 1
                while j < chars.count, closers.contains(chars[j]) { j += 1 }
                // "3.14" and "e.g.x" do not end a sentence: a terminator counts only
                // when whitespace or the end of the text follows it.
                if j == chars.count || chars[j].isWhitespace {
                    flush(end: j)
                    start = j
                    i = j
                    continue
                }
            }
            i += 1
        }
        flush(end: chars.count)

        let language: ReadingLanguage = ScriptDetector.detect(text) == .arabic ? .arabic : .english
        return ReadingPlan(language: language, sentences: sentences)
    }
}
