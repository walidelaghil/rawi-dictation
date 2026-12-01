import Testing
import Foundation
@testable import RawiCore

@Suite("Reading settings") struct ReadingConfigTests {
    @Test("a config with no reading keys gets the defaults") func defaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(config.readHotkey == "ctrl+option+r")
        #expect(config.reading.speed == 1)
        #expect(config.reading.skip == .sentence)
        #expect(config.reading.highlight == .toEnd)
        #expect(config.reading.iconEdge == .right)
        #expect(config.reading.showIcon)
        #expect(!config.reading.autoPanel)
        #expect(config.reading.pauseWhileDictating)
    }

    @Test("a partial reading block keeps what it says and fills the rest") func partial() throws {
        let json = #"{"reading": {"speed": 1.5, "highlight": "only"}}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        #expect(config.reading.speed == 1.5)
        #expect(config.reading.highlight == .only)
        #expect(config.reading.showIcon)
    }

    @Test("it survives a round trip") func roundTrip() throws {
        var config = Config.default
        config.readHotkey = "ctrl+option+y"
        config.reading.iconEdge = .left
        config.reading.arabicVoice = "Majed"
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        #expect(back.readHotkey == "ctrl+option+y")
        #expect(back.reading.iconEdge == .left)
        #expect(back.reading.arabicVoice == "Majed")
    }

    @Test("a typo in a present value is loud") func typo() {
        let json = #"{"reading": {"skip": "chapter"}}"#
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        }
    }
}
