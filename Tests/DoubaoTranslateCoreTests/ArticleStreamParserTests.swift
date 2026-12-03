import Testing
@testable import DoubaoTranslateCore

@Test
func articleStreamCombinesJSONEvents() throws {
    let body = """
    event: json
    data: {"data":{"items":[{"index":1,"res":"世界","detect_lang":"en"}]}}

    event: json
    data: {"data":{"items":[{"index":0,"res":"你好，"}]}}

    event: done
    data: {}
    """
    let request = TranslationRequest(
        text: "Hello, world",
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .doubao
    )
    let result = try ArticleStreamTranslationParser.parse(
        body: body,
        logID: "stream-log",
        request: request
    )
    #expect(result.translatedText == "你好，世界")
    #expect(result.detectedSourceLanguageCode == "en")
    #expect(result.logID == "stream-log")
}

@Test
func articleStreamReportsExpiredLogin() {
    let body = #"data: {"code":710012001,"msg":"登录已过期"}"#
    let request = TranslationRequest(
        text: "Hello",
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .huoshan
    )
    #expect(throws: TranslationAPIError.authenticationExpired) {
        try ArticleStreamTranslationParser.parse(body: body, logID: nil, request: request)
    }
}

@Test
func translationServicesUsePluginEngineCodes() {
    #expect(TranslationService.huoshan.serviceCode == "0")
    #expect(TranslationService.doubao.serviceCode == "1")
    #expect(TranslationService.microsoft.serviceCode == "3")
    #expect(Set(TranslationService.allCases.map(\.serviceCode)).count == 3)
}

@Test
func formattedRequestPreservesMarkdownForTranslation() {
    let request = TranslationRequest(
        text: "Title\nOpening paragraph.",
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .doubao,
        formattedText: "# Title\n\nOpening paragraph."
    )
    #expect(request.normalizedFormattedText == "# Title\n\nOpening paragraph.")
    #expect(request.apiText == "# Title\n\nOpening paragraph.")

    let plainRequest = TranslationRequest(
        text: "Plain text",
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .doubao
    )
    #expect(plainRequest.normalizedFormattedText == nil)
    #expect(plainRequest.apiText == "Plain text")
}

@Test
func formattedStreamResultKeepsFormattingFlag() throws {
    let body = """
    data: {"data":{"items":[{"index":0,"res":"## 标题\\n\\n正文","detect_lang":"en"}]}}
    """
    let request = TranslationRequest(
        text: "Title\nBody",
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .doubao,
        formattedText: "## Title\n\nBody"
    )
    let result = try ArticleStreamTranslationParser.parse(
        body: body,
        logID: nil,
        request: request
    )
    #expect(result.isFormatted)
    #expect(result.translatedText == "## 标题\n\n正文")
}
