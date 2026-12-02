import Foundation

public enum LanguageCatalog {
    public static let fallbackLanguages: [Language] = [
        Language(code: "en", name: "英语", nativeName: "English"),
        Language(code: "ar", name: "阿拉伯语", nativeName: "العربية"),
        Language(code: "de", name: "德语", nativeName: "Deutsch"),
        Language(code: "es", name: "墨西哥西班牙语", nativeName: "Español"),
        Language(code: "es-ES", name: "欧洲西班牙语", nativeName: "Español (España)"),
        Language(code: "fil", name: "菲律宾语", nativeName: "Filipino"),
        Language(code: "fr", name: "法语", nativeName: "Français"),
        Language(code: "id", name: "印度尼西亚语", nativeName: "Bahasa Indonesia"),
        Language(code: "it", name: "意大利语", nativeName: "Italiano"),
        Language(code: "ja", name: "日语", nativeName: "日本語"),
        Language(code: "ko", name: "韩语", nativeName: "한국어"),
        Language(code: "ms", name: "马来语", nativeName: "Bahasa Melayu"),
        Language(code: "pt", name: "葡萄牙语", nativeName: "Português"),
        Language(code: "ru", name: "俄罗斯语", nativeName: "Русский"),
        Language(code: "th", name: "泰语", nativeName: "แบบไทย"),
        Language(code: "uz", name: "乌兹别克语", nativeName: "Oʻzbek"),
        Language(code: "vi", name: "越南语", nativeName: "Tiếng Việt"),
        Language(code: "zh", name: "简体中文", nativeName: "中文（简体）"),
        Language(code: "zh-Hant", name: "繁体中文", nativeName: "中文 (繁體)")
    ]
}

public struct TranslationLanguageResponseParser: Sendable {
    public init() {}

    public func parse(_ data: Data) throws -> [Language] {
        let root = try JSONSerialization.jsonObject(with: data)
        guard
            let object = root as? [String: Any],
            let dataObject = object["data"] as? [String: Any],
            let serviceLanguages = dataObject["service_languages"] as? [String: Any]
        else {
            throw TranslationAPIError.invalidResponse
        }

        let candidateKeys = ["0", "1", "2", "3"]
        for key in candidateKeys {
            guard let rows = serviceLanguages[key] as? [[String: Any]] else {
                continue
            }
            let languages = rows.compactMap { row -> Language? in
                guard
                    let code = row["language_code"] as? String,
                    let name = row["language"] as? String,
                    let nativeName = row["language_loc"] as? String
                else {
                    return nil
                }
                return Language(code: code, name: name, nativeName: nativeName)
            }
            if !languages.isEmpty {
                return languages
            }
        }

        throw TranslationAPIError.invalidResponse
    }
}
