import Foundation
import Testing
@testable import DoubaoTranslateCore

private func request(text: String = "账单") -> TranslationRequest {
    TranslationRequest(
        text: text,
        sourceLanguageCode: nil,
        targetLanguageCode: "en",
        service: .doubao
    )
}

@Test
func decodesDirectTranslationResult() throws {
    let data = Data(#"{"code":0,"data":{"translation":"Bills","detected_language":"zh"}}"#.utf8)
    let result = try APIResponseDecoder.decodeTranslation(
        data: data,
        httpStatus: 200,
        logID: "log-1",
        request: request()
    )

    #expect(result.translatedText == "Bills")
    #expect(result.detectedSourceLanguageCode == "zh")
    #expect(result.logID == "log-1")
    #expect(result.service == .doubao)
}

@Test
func decodesAlternateTranslationShape() throws {
    let data = Data(#"{"data":{"translate_result":{"result":"Bills"}}}"#.utf8)
    let result = try APIResponseDecoder.decodeTranslation(
        data: data,
        httpStatus: 200,
        logID: nil,
        request: request()
    )

    #expect(result.translatedText == "Bills")
}

@Test
func reportsExpiredLogin() {
    let data = Data(#"{"code":710012001,"msg":"登录已过期，请重新登录"}"#.utf8)
    #expect(throws: TranslationAPIError.authenticationExpired) {
        try APIResponseDecoder.decodeTranslation(
            data: data,
            httpStatus: 200,
            logID: nil,
            request: request()
        )
    }
}

@Test
func rejectsInvalidTranslationPayload() {
    let data = Data(#"{"code":0,"data":{}}"#.utf8)
    #expect(throws: TranslationAPIError.invalidResponse) {
        try APIResponseDecoder.decodeTranslation(
            data: data,
            httpStatus: 200,
            logID: nil,
            request: request()
        )
    }
}

@Test
func decodesAuthDisplayName() throws {
    let data = Data(#"{"data":{"user_id_str":"42","name":"测试用户"}}"#.utf8)
    let state = try APIResponseDecoder.decodeAuth(data: data, httpStatus: 200)
    #expect(state == .signedIn(displayName: "测试用户"))
}

@Test
func invalidLongInputFailsValidation() {
    let longRequest = TranslationRequest(
        text: String(repeating: "a", count: TranslationRequest.maximumTextLength + 1),
        sourceLanguageCode: nil,
        targetLanguageCode: "zh",
        service: .doubao
    )
    #expect(throws: TranslationValidationError.textTooLong) {
        try longRequest.validate()
    }
}
