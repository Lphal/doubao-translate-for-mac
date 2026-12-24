import Foundation
import WebKit
import DoubaoTranslateCore

@MainActor
final class TranslationAPI: ObservableObject {
    static let shared = TranslationAPI()

    static let loginURL = URL(
        string: "https://www.doubao.com/browser-extension/login?onboarding=false"
    )!

    private struct HTTPFetchResult {
        let status: Int
        let logID: String?
        let bodyText: String

        var bodyData: Data {
            Data(bodyText.utf8)
        }
    }

    private enum Endpoint {
        static let baseURL = URL(string: "https://www.doubao.com")!
        static let authPath = "/passport/account/info/v2/"
        static let articleTranslatePath = "/samantha/plugin/stream_article_translate"
        static let detectLanguagePath = "/samantha/plugin/detect_lang"
    }

    @Published private(set) var authState: AuthState = .checking
    @Published private(set) var hasAttemptedAuthentication = false

    private let cookieStore = WKWebsiteDataStore.default().httpCookieStore
    private var urlSession: URLSession
    private let instanceID: String
    private let webTabID = UUID().uuidString
    private var didWarmCookieStore = false

    init() {
        urlSession = Self.makeURLSession()

        if let storedID = UserDefaults.standard.string(forKey: "requestInstanceID") {
            instanceID = storedID
        } else {
            let first = String(Int.random(in: 100_000_000...999_999_999))
            let second = String(Int.random(in: 100_000_000...999_999_999))
            let generatedID = first + second + "0"
            UserDefaults.standard.set(generatedID, forKey: "requestInstanceID")
            instanceID = generatedID
        }
    }

    /// 长时间闲置或系统休眠后，HTTP/2 连接可能处于失效状态。
    /// 超时后重建 session，让下一次翻译从新连接开始。
    func resetConnection() {
        urlSession.invalidateAndCancel()
        urlSession = Self.makeURLSession()
    }

    func authStatus() async throws -> AuthState {
        defer {
            hasAttemptedAuthentication = true
        }

        await warmCookieStoreIfNeeded()

        do {
            let result = try await fetch(
                path: Endpoint.authPath,
                method: "GET",
                body: nil,
                extraParameters: [:]
            )
            let state = try APIResponseDecoder.decodeAuth(
                data: result.bodyData,
                httpStatus: result.status
            )
            authState = state
            return state
        } catch let error as TranslationAPIError where error == .authenticationExpired {
            authState = .signedOut
            return .signedOut
        }
    }

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        try request.validate()

        do {
            if request.richTextMode == .enhanced,
               let formatted = request.normalizedFormattedText,
               let plan = FormattedTranslationPlan(markdown: formatted) {
                var results: [TranslationResult] = []
                // 每批最多三个请求，保持原文顺序并避免一次发出过多请求。
                for start in stride(from: 0, to: plan.parts.count, by: 3) {
                    let end = min(start + 3, plan.parts.count)
                    let batch = try await withThrowingTaskGroup(of: (Int, TranslationResult).self) { group in
                        for index in start..<end {
                            let part = plan.parts[index]
                            let plain = MarkdownTextRenderer.plainText(from: part.text)
                            let partRequest = TranslationRequest(
                                text: plain, sourceLanguageCode: request.sourceLanguageCode,
                                targetLanguageCode: request.targetLanguageCode, service: request.service,
                                formattedText: part.preserveFormatting ? part.text : nil,
                                richTextMode: .simple
                            )
                            group.addTask {
                                (index, try await self.translateUsingArticleStream(partRequest))
                            }
                        }
                        var values: [(Int, TranslationResult)] = []
                        for try await value in group { values.append(value) }
                        return values.sorted { $0.0 < $1.0 }.map(\.1)
                    }
                    results.append(contentsOf: batch)
                }
                guard let first = results.first else { throw TranslationAPIError.invalidResponse }
                return TranslationResult(
                    sourceText: request.normalizedText,
                    translatedText: plan.assemble(results.map(\.translatedText)),
                    detectedSourceLanguageCode: first.detectedSourceLanguageCode,
                    targetLanguageCode: first.targetLanguageCode,
                    service: first.service, logID: first.logID, isFormatted: true
                )
            }
            return try await translateUsingArticleStream(request)
        } catch let error as TranslationAPIError where error == .authenticationExpired {
            authState = .expired
            throw error
        }
    }

    func detectLanguage(text: String) async throws -> DetectedLanguage {
        let bodyData = try JSONSerialization.data(withJSONObject: ["raw_text": text])
        let response = try await fetch(
            path: Endpoint.detectLanguagePath,
            method: "POST",
            body: bodyData,
            extraParameters: [:]
        )
        return try APIResponseDecoder.decodeDetectedLanguage(
            data: response.bodyData,
            httpStatus: response.status
        )
    }

    func logout() async {
        let cookies = await cookieStore.allCookies()
        let doubaoCookies = cookies.filter { cookie in
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return domain == "doubao.com" || domain.hasSuffix(".doubao.com")
        }
        for cookie in doubaoCookies {
            await cookieStore.deleteCookie(cookie)
        }
        authState = .signedOut
    }

    private func translateUsingArticleStream(_ request: TranslationRequest) async throws -> TranslationResult {
        let body: [String: Any] = [
            "raw_text": [request.apiText],
            "target_lang": request.targetLanguageCode,
            "translate_service": request.service.serviceCode,
            "scene": 0
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        let response = try await fetch(
            path: Endpoint.articleTranslatePath,
            method: "POST",
            body: bodyData,
            extraParameters: [:]
        )
        return try ArticleStreamTranslationParser.parse(
            body: response.bodyText,
            logID: response.logID,
            request: request
        )
    }

    private func fetch(
        path: String,
        method: String,
        body: Data?,
        extraParameters: [String: String]
    ) async throws -> HTTPFetchResult {
        var parameters: [String: String] = [
            "aid": "586864",
            "real_aid": "586864",
            "device_platform": "web",
            "language": "zh",
            "browser_language": Locale.preferredLanguages.first ?? "zh-CN",
            "pkg_type": "release_version",
            "device_id": instanceID,
            "tea_uuid": instanceID,
            "web_id": instanceID,
            "web_tab_id": webTabID,
            "region": "cn",
            "sys_region": "cn",
            "version": "1.38.0",
            "version_code": "20800",
            "samantha_web": "1",
            "use-olympus-account": "1",
            "is_new_user": "0"
        ]
        parameters.merge(extraParameters) { _, new in new }

        guard var components = URLComponents(
            url: Endpoint.baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw TranslationAPIError.invalidResponse
        }
        components.queryItems = parameters
            .sorted(by: { $0.key < $1.key })
            .map(URLQueryItem.init(name:value:))
        guard let url = components.url else {
            throw TranslationAPIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("str", forHTTPHeaderField: "Agw-Js-Conv")
        request.setValue("https://www.doubao.com", forHTTPHeaderField: "Origin")
        request.setValue(
            "https://www.doubao.com/browser-extension/welcome",
            forHTTPHeaderField: "Referer"
        )
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " +
                "(KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        let cookies = await cookieStore.allCookies()
        let relevantCookies = cookies.filter { cookie in
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return domain == "doubao.com" || domain.hasSuffix(".doubao.com")
        }
        if let cookieHeader = HTTPCookie.requestHeaderFields(with: relevantCookies)["Cookie"] {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch is URLError {
            throw TranslationAPIError.disconnected
        } catch {
            throw TranslationAPIError.disconnected
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranslationAPIError.invalidResponse
        }

        await storeCookies(from: httpResponse, url: url)

        return HTTPFetchResult(
            status: httpResponse.statusCode,
            logID: httpResponse.value(forHTTPHeaderField: "x-tt-logid"),
            bodyText: String(decoding: data, as: UTF8.self)
        )
    }

    /// 启动初期 WebKit 可能尚未把持久化 Cookie 从磁盘加载进内存，
    /// 此时直接请求会拿到空 Cookie 而误判为未登录。先触发一次数据加载再检查。
    private func warmCookieStoreIfNeeded() async {
        guard !didWarmCookieStore else {
            return
        }
        didWarmCookieStore = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            WKWebsiteDataStore.default().fetchDataRecords(ofTypes: [WKWebsiteDataTypeCookies]) { _ in
                continuation.resume()
            }
        }
        _ = await cookieStore.allCookies()
    }

    private func storeCookies(from response: HTTPURLResponse, url: URL) async {
        let headerFields = response.allHeaderFields.reduce(into: [String: String]()) { result, entry in
            guard let key = entry.key as? String else {
                return
            }
            result[key] = String(describing: entry.value)
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        for cookie in cookies {
            await cookieStore.setCookie(cookie)
        }
    }

    private static func makeURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 45
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }
}

private extension WKHTTPCookieStore {
    func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }

    func setCookie(_ cookie: HTTPCookie) async {
        await withCheckedContinuation { continuation in
            setCookie(cookie) {
                continuation.resume()
            }
        }
    }

    func deleteCookie(_ cookie: HTTPCookie) async {
        await withCheckedContinuation { continuation in
            delete(cookie) {
                continuation.resume()
            }
        }
    }
}
