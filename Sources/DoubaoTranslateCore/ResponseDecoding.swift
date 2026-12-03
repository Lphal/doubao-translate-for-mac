import Foundation

public struct DetectedLanguage: Equatable, Sendable {
    public let code: String

    public init(code: String) {
        self.code = code
    }
}

public enum APIResponseDecoder {
    public static func decodeTranslation(
        data: Data,
        httpStatus: Int,
        logID: String?,
        request: TranslationRequest
    ) throws -> TranslationResult {
        let root = try jsonObject(from: data)
        try validate(root: root, httpStatus: httpStatus)

        let candidates = [
            "translation",
            "translated_text",
            "translate_result",
            "translatedText",
            "result",
            "text",
            "content",
            "res"
        ]

        guard let translatedText = findPreferredString(in: root, keys: candidates) else {
            throw TranslationAPIError.invalidResponse
        }

        let detectedCode = findPreferredString(
            in: root,
            keys: ["detected_language", "source_language", "source_lang", "detected_lang"]
        )

        return TranslationResult(
            sourceText: request.normalizedText,
            translatedText: translatedText.trimmingCharacters(in: .whitespacesAndNewlines),
            detectedSourceLanguageCode: detectedCode,
            targetLanguageCode: request.targetLanguageCode,
            service: request.service,
            logID: logID,
            isFormatted: request.normalizedFormattedText != nil
        )
    }

    public static func decodeDetectedLanguage(data: Data, httpStatus: Int) throws -> DetectedLanguage {
        let root = try jsonObject(from: data)
        try validate(root: root, httpStatus: httpStatus)
        guard let code = findPreferredString(
            in: root,
            keys: ["detected_language", "language", "lang", "source_language", "source_lang"]
        ) else {
            throw TranslationAPIError.invalidResponse
        }
        return DetectedLanguage(code: code)
    }

    public static func decodeAuth(data: Data, httpStatus: Int) throws -> AuthState {
        let root = try jsonObject(from: data)
        try validate(root: root, httpStatus: httpStatus)

        guard let object = root as? [String: Any] else {
            throw TranslationAPIError.invalidResponse
        }

        let dataObject = object["data"] as? [String: Any]
        let userID = stringValue(dataObject?["user_id_str"]) ?? stringValue(object["user_id_str"])
        guard let userID, !userID.isEmpty, userID != "0" else {
            return .signedOut
        }
        let name = stringValue(dataObject?["name"]) ?? stringValue(dataObject?["nickname"])
        return .signedIn(displayName: name)
    }

    private static func jsonObject(from data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw TranslationAPIError.invalidResponse
        }
    }

    private static func validate(root: Any, httpStatus: Int) throws {
        if !(200..<300).contains(httpStatus) {
            throw TranslationAPIError.http(
                status: httpStatus,
                message: findPreferredString(in: root, keys: ["msg", "message"]) ?? ""
            )
        }

        guard let object = root as? [String: Any] else {
            return
        }

        let code = intValue(object["code"]) ?? intValue(object["status_code"])
        guard let code, code != 0 else {
            return
        }
        if code == 710_012_001 {
            throw TranslationAPIError.authenticationExpired
        }
        let message = findPreferredString(in: root, keys: ["msg", "message"]) ?? ""
        throw TranslationAPIError.server(code: code, message: message)
    }

    private static func findPreferredString(in value: Any, keys: [String]) -> String? {
        for key in keys {
            if let found = findString(in: value, matchingKey: key) {
                return found
            }
        }
        return nil
    }

    private static func findString(in value: Any, matchingKey targetKey: String) -> String? {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary {
                if key.caseInsensitiveCompare(targetKey) == .orderedSame, let string = stringValue(child), !string.isEmpty {
                    return string
                }
            }
            for child in dictionary.values {
                if let found = findString(in: child, matchingKey: targetKey) {
                    return found
                }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = findString(in: child, matchingKey: targetKey) {
                    return found
                }
            }
        }
        return nil
    }

    private static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            string
        case let number as NSNumber:
            number.stringValue
        default:
            nil
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            number.intValue
        case let string as String:
            Int(string)
        default:
            nil
        }
    }
}
