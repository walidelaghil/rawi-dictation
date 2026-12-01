import Testing
@testable import RawiCore

@Suite("Voice chooser") struct VoiceChooserTests {
    let ava = SpeechVoice(id: "a", name: "Ava", language: .english, isNatural: false)
    let samantha = SpeechVoice(id: "s", name: "Samantha", language: .english, isNatural: false)
    let heart = SpeechVoice(id: "h", name: "Heart", language: .english, isNatural: true)
    let majed = SpeechVoice(id: "m", name: "Majed", language: .arabic, isNatural: false)
    let laila = SpeechVoice(id: "l", name: "Laila", language: .arabic, isNatural: false)

    @Test("the voice you picked wins when it is installed") func preferred() {
        let v = VoiceChooser.choose(language: .english, preferred: "Samantha", from: [ava, samantha, heart])
        #expect(v == samantha)
    }

    @Test("with no preference English uses a natural voice if installed") func naturalFirst() {
        let v = VoiceChooser.choose(language: .english, preferred: "", from: [ava, heart])
        #expect(v == heart)
    }

    @Test("with no natural voice English falls back to an Apple voice") func appleFloor() {
        let v = VoiceChooser.choose(language: .english, preferred: "", from: [ava, majed])
        #expect(v == ava)
    }

    @Test("a preference that is gone falls back instead of failing") func goneVoice() {
        let v = VoiceChooser.choose(language: .english, preferred: "Heart", from: [ava])
        #expect(v == ava)
    }

    @Test("Arabic never gets an English voice, even a natural one") func arabicOnly() {
        let v = VoiceChooser.choose(language: .arabic, preferred: "Heart", from: [heart, ava, laila])
        #expect(v == laila)
    }

    @Test("no voice for the language is nil") func none() {
        #expect(VoiceChooser.choose(language: .arabic, preferred: "", from: [ava, heart]) == nil)
    }
}
