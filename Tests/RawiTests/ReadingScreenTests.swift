import Testing
import Foundation
@testable import RawiCore

@MainActor
@Suite("Reading screen") struct ReadingScreenTests {
    @Test("Reading sits under Customize, right after Destinations") func rail() {
        let customize = Screen.groups.first { $0.title == "Customize" }!
        #expect(customize.items.last == .reading)
        #expect(customize.items.dropLast().last == .destinations)
        #expect(Screen.groups.last!.items == [.settings])
    }

    @Test("Settings moves to ⌘10 and Reading takes ⌘9") func numbers() {
        #expect((Screen.allCases.firstIndex(of: .reading) ?? 0) + 1 == 9)
        #expect((Screen.allCases.firstIndex(of: .settings) ?? 0) + 1 == 10)
    }

    @Test("the read key lives on the Reading screen, not in Settings' key list") func keyList() {
        #expect(SettingsViewModel.Key.settingsKeys.contains(.read) == false)
        #expect(SettingsViewModel.Key.allCases.contains(.read))
    }

    @Test("assigning the read key writes readHotkey and refuses a clash") func assignRead() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rawi-read-\(UUID()).json")
        let model = SettingsViewModel(config: .default, url: url, inputMonitoringGranted: false)
        #expect(model.assign("ctrl+option+y", to: .read) == .saved)
        #expect(model.config.readHotkey == "ctrl+option+y")
        #expect(model.assign("ctrl+option+t", to: .read) == .clashes(with: .transform))
        #expect(model.config.readHotkey == "ctrl+option+y")
    }
}
