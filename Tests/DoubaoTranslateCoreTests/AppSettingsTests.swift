import Foundation
import Testing
@testable import DoubaoTranslateCore

private func makeDefaults() -> UserDefaults {
    let suiteName = "AppSettingsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}

@Test
func richTextModesDefaultAndPersist() {
    let defaults = makeDefaults()
    let settings = AppSettings(defaults: defaults)
    #expect(settings.richTextMode == .none)
    for mode in RichTextMode.allCases {
        settings.richTextMode = mode
        #expect(AppSettings(defaults: defaults).richTextMode == mode)
    }
}

@Test
func legacyRichTextSettingMigratesWithoutOverridingNewMode() {
    let defaults = makeDefaults()
    defaults.set(true, forKey: "richTextEnabled")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.richTextMode == .enhanced)
    settings.richTextMode = .none
    #expect(AppSettings(defaults: defaults).richTextMode == .none)
}

@Test
func selectionTranslationDefaultsToEnabled() {
    let settings = AppSettings(defaults: makeDefaults())
    #expect(settings.selectionTranslationEnabled)
    #expect(settings.selectionBlacklist.isEmpty)
}

@Test
func selectionTranslationTogglePersists() {
    let defaults = makeDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.selectionTranslationEnabled = false
    #expect(!AppSettings(defaults: defaults).selectionTranslationEnabled)
}

@Test
func selectionBlacklistRoundTrips() {
    let defaults = makeDefaults()
    let settings = AppSettings(defaults: defaults)
    let apps = [BlacklistedApp(bundleID: "com.example.app", name: "示例")]
    settings.selectionBlacklist = apps
    #expect(AppSettings(defaults: defaults).selectionBlacklist == apps)
}

@Test
func textHeightSettingsDefaultToFiveLines() {
    let settings = AppSettings(defaults: makeDefaults())
    #expect(settings.selectionResultMaxLines == 5)
    #expect(settings.mainInputMaxLines == 5)
    #expect(settings.mainOutputMaxLines == 5)
}

@Test
func textHeightSettingsPersistAndClamp() {
    let defaults = makeDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.selectionResultMaxLines = 8
    settings.mainInputMaxLines = 21
    settings.mainOutputMaxLines = 1

    let restored = AppSettings(defaults: defaults)
    #expect(restored.selectionResultMaxLines == 8)
    #expect(restored.mainInputMaxLines == 20)
    #expect(restored.mainOutputMaxLines == 2)
}
