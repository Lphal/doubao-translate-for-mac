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
