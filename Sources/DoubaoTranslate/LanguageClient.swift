import Foundation
import DoubaoTranslateCore

struct TranslationLanguageClient: Sendable {
    private let endpoint = URL(string: "https://www.doubao.com/samantha/plugin/translation/language_list")!

    func fetchLanguages() async throws -> [Language] {
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 15
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard response is HTTPURLResponse else {
            throw TranslationAPIError.invalidResponse
        }
        return try TranslationLanguageResponseParser().parse(data)
    }
}
