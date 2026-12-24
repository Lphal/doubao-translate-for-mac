import Foundation

public enum TranslationService: String, CaseIterable, Codable, Sendable {
    case huoshan
    case doubao
    case microsoft

    public var displayName: String {
        switch self {
        case .huoshan:
            "火山翻译"
        case .doubao:
            "豆包翻译"
        case .microsoft:
            "微软翻译"
        }
    }

    public var systemImage: String {
        switch self {
        case .huoshan:
            "flame.fill"
        case .doubao:
            "face.smiling.inverse"
        case .microsoft:
            "square.grid.2x2.fill"
        }
    }

    /// 豆包 Web/插件接口对翻译引擎的取值（见插件源码 Uk 枚举）：
    /// "0" 火山翻译、"1" 豆包 LLM 翻译、"3" 微软翻译。
    /// 传其他值（包括 rawValue）服务端会静默回退到火山引擎。
    public var serviceCode: String {
        switch self {
        case .huoshan:
            "0"
        case .doubao:
            "1"
        case .microsoft:
            "3"
        }
    }
}

public struct Language: Codable, Hashable, Identifiable, Sendable {
    public let code: String
    public let name: String
    public let nativeName: String

    public var id: String { code }

    public init(code: String, name: String, nativeName: String) {
        self.code = code
        self.name = name
        self.nativeName = nativeName
    }

    public var detailLabel: String {
        name == nativeName ? name : "\(name) · \(nativeName)"
    }
}

public struct TranslationRequest: Equatable, Sendable {
    public static let maximumTextLength = 10_000

    public let text: String
    public let sourceLanguageCode: String?
    public let targetLanguageCode: String
    public let service: TranslationService
    public let formattedText: String?
    public let richTextMode: RichTextMode

    public init(
        text: String,
        sourceLanguageCode: String?,
        targetLanguageCode: String,
        service: TranslationService,
        formattedText: String? = nil,
        richTextMode: RichTextMode = .enhanced
    ) {
        self.text = text
        self.sourceLanguageCode = sourceLanguageCode
        self.targetLanguageCode = targetLanguageCode
        self.service = service
        self.formattedText = formattedText
        self.richTextMode = richTextMode
    }

    public var normalizedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 富文本格式只在原文确实带有结构时使用，避免普通文本中的
    /// Markdown 符号被翻译服务误认为格式语法。
    public var normalizedFormattedText: String? {
        guard let formattedText else {
            return nil
        }
        let formatted = formattedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !formatted.isEmpty, formatted != normalizedText else {
            return nil
        }
        return formatted
    }

    public var apiText: String {
        normalizedFormattedText ?? normalizedText
    }

    public func validate() throws {
        guard !normalizedText.isEmpty else {
            throw TranslationValidationError.emptyText
        }
        guard normalizedText.count <= Self.maximumTextLength else {
            throw TranslationValidationError.textTooLong
        }
        guard !targetLanguageCode.isEmpty else {
            throw TranslationValidationError.missingTargetLanguage
        }
    }
}

public enum TranslationValidationError: Error, Equatable, LocalizedError, Sendable {
    case emptyText
    case textTooLong
    case missingTargetLanguage

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            "请输入要翻译的文字"
        case .textTooLong:
            "单次最多翻译 \(TranslationRequest.maximumTextLength) 个字符"
        case .missingTargetLanguage:
            "请选择目标语言"
        }
    }
}

public struct TranslationResult: Equatable, Sendable {
    public let sourceText: String
    public let translatedText: String
    public let detectedSourceLanguageCode: String?
    public let targetLanguageCode: String
    public let service: TranslationService
    public let logID: String?
    public let isFormatted: Bool

    public init(
        sourceText: String,
        translatedText: String,
        detectedSourceLanguageCode: String?,
        targetLanguageCode: String,
        service: TranslationService,
        logID: String?,
        isFormatted: Bool = false
    ) {
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.detectedSourceLanguageCode = detectedSourceLanguageCode
        self.targetLanguageCode = targetLanguageCode
        self.service = service
        self.logID = logID
        self.isFormatted = isFormatted
    }
}

public enum AuthState: Equatable, Sendable {
    case checking
    case signedOut
    case signedIn(displayName: String?)
    case expired

    public var isSignedIn: Bool {
        if case .signedIn = self {
            return true
        }
        return false
    }
}

public enum TranslationAPIError: Error, Equatable, LocalizedError, Sendable {
    case notReady
    case notAuthenticated
    case authenticationExpired
    case invalidResponse
    case server(code: Int, message: String)
    case http(status: Int, message: String)
    case disconnected
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .notReady:
            "翻译服务尚未准备好，请稍后重试"
        case .notAuthenticated:
            "请先登录豆包账号"
        case .authenticationExpired:
            "豆包登录已过期，请重新登录"
        case .invalidResponse:
            "翻译服务返回了无法识别的数据"
        case let .server(_, message):
            message.isEmpty ? "翻译服务暂时不可用" : message
        case let .http(status, message):
            message.isEmpty ? "网络请求失败（HTTP \(status)）" : message
        case .disconnected:
            "无法连接豆包服务，请检查网络"
        case .timedOut:
            "翻译请求超时，请重试"
        }
    }
}

public enum TargetLanguagePolicy {
    public static func defaultTargetCode(for text: String, availableLanguages: [Language]) -> String {
        let preferredCode = containsCJK(text) ? "en" : "zh"
        if availableLanguages.contains(where: { $0.code == preferredCode }) {
            return preferredCode
        }
        return availableLanguages.first?.code ?? preferredCode
    }

    /// 根据文本字符粗略推断源语言（仅用于判断翻译方向，不替代服务端检测）。
    public static func inferredSourceCode(for text: String) -> String {
        containsCJK(text) ? "zh" : "en"
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
                true
            default:
                false
            }
        }
    }
}
