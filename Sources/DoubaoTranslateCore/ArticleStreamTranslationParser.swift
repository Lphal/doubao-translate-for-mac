import Foundation

public enum ArticleStreamTranslationParser {
    public static func parse(
        body: String,
        logID: String?,
        request: TranslationRequest
    ) throws -> TranslationResult {
        if let result = try? APIResponseDecoder.decodeTranslation(
            data: Data(body.utf8),
            httpStatus: 200,
            logID: logID,
            request: request
        ) {
            return result
        }

        var translatedItems: [Int: String] = [:]
        var unindexedFragments: [String] = []
        var errorCode: Int?
        var errorMessage = ""
        var detectedLanguageCode: String?

        for payload in payloads(from: body) {
            guard payload != "[DONE]",
                  let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data)
            else {
                continue
            }

            if let code = findInt(in: object, key: "code"), code != 0 {
                errorCode = code
                errorMessage = findString(in: object, key: "msg") ??
                    findString(in: object, key: "message") ??
                    ""
                continue
            }

            if detectedLanguageCode == nil {
                detectedLanguageCode = findString(in: object, key: "detect_lang")
            }

            if let items = findItems(in: object) {
                for item in items {
                    guard let text = item.text, !text.isEmpty else {
                        continue
                    }
                    if let index = item.index {
                        translatedItems[index] = text
                    } else {
                        unindexedFragments.append(text)
                    }
                }
            }
        }

        if let errorCode {
            if errorCode == 710_012_001 {
                throw TranslationAPIError.authenticationExpired
            }
            throw TranslationAPIError.server(code: errorCode, message: errorMessage)
        }

        let indexedText = translatedItems.keys.sorted().compactMap { translatedItems[$0] }.joined()
        let text = (indexedText + unindexedFragments.joined())
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw TranslationAPIError.invalidResponse
        }

        return TranslationResult(
            sourceText: request.normalizedText,
            translatedText: text,
            detectedSourceLanguageCode: detectedLanguageCode,
            targetLanguageCode: request.targetLanguageCode,
            service: request.service,
            logID: logID,
            isFormatted: request.normalizedFormattedText != nil
        )
    }

    private struct Item {
        let index: Int?
        let text: String?
    }

    private static func payloads(from body: String) -> [String] {
        let blocks = body.components(separatedBy: "\n\n")
        if blocks.contains(where: { $0.contains("data:") }) {
            return blocks.flatMap { block -> [String] in
                let lines = block.split(whereSeparator: \.isNewline)
                    .map(String.init)
                    .filter { $0.hasPrefix("data:") }
                    .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if lines.isEmpty {
                    return []
                }
                return [lines.joined(separator: "\n")]
            }
        }

        return body.split(whereSeparator: \.isNewline)
            .map(String.init)
            .map { line in
                if line.hasPrefix("data:") {
                    return String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                }
                return line.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }

    private static func findItems(in value: Any) -> [Item]? {
        if let dictionary = value as? [String: Any] {
            if let rows = dictionary["items"] as? [[String: Any]] {
                return rows.map { row in
                    Item(
                        index: intValue(row["index"]),
                        text: stringValue(row["res"]) ?? stringValue(row["text"])
                    )
                }
            }
            for child in dictionary.values {
                if let items = findItems(in: child) {
                    return items
                }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let items = findItems(in: child) {
                    return items
                }
            }
        }
        return nil
    }

    private static func findString(in value: Any, key targetKey: String) -> String? {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary where key.caseInsensitiveCompare(targetKey) == .orderedSame {
                if let string = stringValue(child) {
                    return string
                }
            }
            for child in dictionary.values {
                if let found = findString(in: child, key: targetKey) {
                    return found
                }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = findString(in: child, key: targetKey) {
                    return found
                }
            }
        }
        return nil
    }

    private static func findInt(in value: Any, key targetKey: String) -> Int? {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary where key.caseInsensitiveCompare(targetKey) == .orderedSame {
                if let number = intValue(child), number != 0 {
                    return number
                }
            }
            for child in dictionary.values {
                if let found = findInt(in: child, key: targetKey) {
                    return found
                }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = findInt(in: child, key: targetKey) {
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
