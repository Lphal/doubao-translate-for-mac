import Testing
@testable import DoubaoTranslateCore

@Test
func chineseTextDefaultsToEnglish() {
    #expect(
        TargetLanguagePolicy.defaultTargetCode(
            for: "账单",
            availableLanguages: LanguageCatalog.fallbackLanguages
        ) == "en"
    )
}

@Test
func nonChineseTextDefaultsToChinese() {
    #expect(
        TargetLanguagePolicy.defaultTargetCode(
            for: "Bills",
            availableLanguages: LanguageCatalog.fallbackLanguages
        ) == "zh"
    )
}

@Test
func unavailablePreferenceFallsBackToFirstLanguage() {
    let languages = [Language(code: "fr", name: "法语", nativeName: "Français")]
    #expect(TargetLanguagePolicy.defaultTargetCode(for: "账单", availableLanguages: languages) == "fr")
}

@Test
func infersChineseSourceForCJKText() {
    #expect(TargetLanguagePolicy.inferredSourceCode(for: "账单") == "zh")
    #expect(TargetLanguagePolicy.inferredSourceCode(for: "請求書") == "zh")
}

@Test
func infersEnglishSourceForNonCJKText() {
    #expect(TargetLanguagePolicy.inferredSourceCode(for: "Bills") == "en")
    #expect(TargetLanguagePolicy.inferredSourceCode(for: "Перевод") == "en")
}
