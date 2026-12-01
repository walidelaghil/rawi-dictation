import Testing
import AVFoundation
@testable import RawiCore

@Suite("Apple speech rate") struct AppleSpeechRateTests {
    @Test("1x is the system default rate") func normal() {
        #expect(AppleSpeechEngine.rate(forSpeed: 1) == AVSpeechUtteranceDefaultSpeechRate)
    }
    @Test("faster is a higher rate and slower a lower one") func ordering() {
        #expect(AppleSpeechEngine.rate(forSpeed: 1.5) > AppleSpeechEngine.rate(forSpeed: 1))
        #expect(AppleSpeechEngine.rate(forSpeed: 0.75) < AppleSpeechEngine.rate(forSpeed: 1))
    }
    @Test("it never leaves the range AVFoundation accepts") func clamped() {
        #expect(AppleSpeechEngine.rate(forSpeed: 3) <= AVSpeechUtteranceMaximumSpeechRate)
        #expect(AppleSpeechEngine.rate(forSpeed: 0.01) >= AVSpeechUtteranceMinimumSpeechRate)
    }
}
