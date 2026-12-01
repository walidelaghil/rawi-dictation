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

    @Test("Reading takes ⌘9 and Settings takes ⌘0, through the one shared helper") func numbers() {
        let reading = Screen.allCases.firstIndex(of: .reading) ?? -1
        let settings = Screen.allCases.firstIndex(of: .settings) ?? -1
        #expect(Screen.shortcutKey(at: reading) == "9")
        #expect(Screen.shortcutKey(at: settings) == "0")
        #expect(Screen.shortcutKey(at: 0) == "1")
        #expect(Screen.shortcutKey(at: 8) == "9")
        #expect(Screen.shortcutKey(at: 9) == "0")
        #expect(Screen.shortcut(for: .settings) == "0")
    }

    @Test("the clash advice names Read aloud's own screen when it is involved") func clashAdvice() {
        #expect(SettingsViewModel.clashAdvice(for: ["Dictate", "Cancel"])
                .hasSuffix("Click either and press a different one."))
        let read = SettingsViewModel.clashAdvice(for: ["Dictate", "Read aloud"])
        #expect(read.contains("Change Read aloud on the Reading screen."))
        #expect(!read.contains("Click either"))
    }

    @Test("the pending accessibility state can be re-read") func refresh() {
        let model = ReadingViewModel()
        model.refreshAccessibility()
        #expect(model.accessibilityGranted == Permissions.current().accessibility)
    }

    @Test("natural voices are offered only when there is a download to run") func offersNatural() {
        let model = ReadingViewModel()
        #expect(model.offersNatural == false)          // no download wired: no dead button
        model.downloadNatural = {}
        #expect(model.offersNatural)
        model.naturalInstalled = true
        #expect(model.offersNatural == false)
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

@Suite("Reading screen copy and panel speed") struct ReadingScreenCopyTests {
    @Test("the Services switch says what it can do, and where to hide the entry") func servicesCopy() {
        #expect(ReadingScreenText.servicesTitle == "Allow Read with Rawi from Services")
        #expect(ReadingScreenText.servicesHelp
                == "To hide it from the menu, turn it off in System Settings, Keyboard, Keyboard Shortcuts, Services.")
    }

    @Test("the in-app highlight switch is hidden until in-place highlight exists") func inAppHidden() {
        #expect(!ReadingScreenText.showsInAppHighlight)
    }

    @Test("the panel offers every speed step, the current one marked") func speedChips() {
        let chips = ReadingIconStyle.speedChips(current: 1.5)
        #expect(chips.map(\.speed) == [0.75, 1, 1.25, 1.5, 2, 3])
        #expect(chips.map(\.label) == ["0.75×", "1×", "1.25×", "1.5×", "2×", "3×"])
        #expect(chips.filter(\.selected).map(\.speed) == [1.5])
    }

    @Test("a speed between steps marks none") func speedBetween() {
        #expect(ReadingIconStyle.speedChips(current: 1.1).allSatisfy { !$0.selected })
    }
}
