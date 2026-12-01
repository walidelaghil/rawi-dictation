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

    /// A short line with no closing mark, like a heading or a list item, stands alone.
    static let headingWordLimit = 6

    /// Lines are not sentences. A single line break is a soft wrap (a PDF, a
    /// plain-text mail, a terminal) and reads as a space, unless the line before
    /// it ends a sentence or is a heading. Two or more breaks start a paragraph.
    public static func make(text: String) -> ReadingPlan {
        let chars = Array(text)
        var sentences: [ReadingSentence] = []
        var paragraph = 0
        var start = 0
        var lineStart = 0

        func flush(end: Int) {
            var s = start, e = end
            while s < e, chars[s].isWhitespace { s += 1 }
            while e > s, chars[e - 1].isWhitespace { e -= 1 }
            if s < e {
                // A soft wrap inside the sentence is read as a space; one Character
                // for one, so the range still maps back to the source.
                let spoken = String(chars[s..<e].map { $0.isNewline ? " " : $0 })
                sentences.append(ReadingSentence(text: spoken, paragraph: paragraph, range: s..<e))
            }
        }

        func endsSentence(_ line: ArraySlice<Character>) -> Bool {
            var e = line.endIndex
            while e > line.startIndex, line[e - 1].isWhitespace { e -= 1 }
            while e > line.startIndex, closers.contains(line[e - 1]) { e -= 1 }
            return e > line.startIndex && terminators.contains(line[e - 1])
        }

        /// The pending sentence began on this line and the line is short: a heading.
        func isHeading(lineEnd: Int) -> Bool {
            var s = start
            while s < lineEnd, chars[s].isWhitespace { s += 1 }
            guard s >= lineStart else { return false }
            let words = chars[lineStart..<lineEnd].split(whereSeparator: \.isWhitespace)
            return words.count <= headingWordLimit
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isNewline {
                var k = i, breaks = 0
                while k < chars.count, chars[k].isWhitespace {
                    if chars[k].isNewline { breaks += 1 }
                    k += 1
                }
                let soft = breaks == 1 && k < chars.count
                    && !endsSentence(chars[lineStart..<i]) && !isHeading(lineEnd: i)
                if soft {
                    lineStart = k
                    i = k
                    continue
                }
                flush(end: i)
                start = i + 1
                lineStart = i + 1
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
