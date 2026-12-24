import Foundation

/// 将标题和链接拆成可独立翻译的片段，同时保留 Markdown 结构。
public struct FormattedTranslationPlan: Sendable {
    public struct Part: Sendable {
        public let text: String
        public let preserveFormatting: Bool
        public let prefix: String
        public let suffix: String
        public let isLink: Bool
    }

    public let parts: [Part]

    public init?(markdown: String) {
        let headingPattern = try! NSRegularExpression(pattern: #"(?m)^#{1,6} "#)
        let linkPattern = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\(((?:\\.|[^)])+)\)"#)
        let fullRange = NSRange(markdown.startIndex..., in: markdown)
        guard headingPattern.firstMatch(in: markdown, range: fullRange) != nil ||
                linkPattern.firstMatch(in: markdown, range: fullRange) != nil else { return nil }

        let separator = try! NSRegularExpression(pattern: #"\r?\n\s*\r?\n"#)
        let heading = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.+)$"#, options: .dotMatchesLineSeparators)
        let blocks = separator.split(markdown).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var result: [Part] = []
        for (index, block) in blocks.enumerated() {
            let range = NSRange(block.startIndex..., in: block)
            let match = heading.firstMatch(in: block, range: range)
            let headingPrefix = match.flatMap { Range($0.range(at: 1), in: block) }.map { String(block[$0]) + " " } ?? ""
            let content = match.flatMap { Range($0.range(at: 2), in: block) }.map { String(block[$0]) } ?? block
            let blockPrefix = (index == 0 ? "" : "\n\n") + headingPrefix
            let links = linkPattern.matches(in: content, range: NSRange(content.startIndex..., in: content))
            if links.isEmpty {
                result.append(Part(text: content, preserveFormatting: match == nil, prefix: blockPrefix, suffix: "", isLink: false))
                continue
            }
            var position = content.startIndex
            var prefix = blockPrefix
            func append(_ text: String, linkURL: String? = nil) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, let range = text.range(of: trimmed) else {
                    prefix += text
                    return
                }
                let before = String(text[..<range.lowerBound])
                let after = String(text[range.upperBound...])
                result.append(Part(text: trimmed, preserveFormatting: false,
                                   prefix: prefix + before + (linkURL == nil ? "" : "["),
                                   suffix: (linkURL.map { "](" + $0 + ")" } ?? "") + after,
                                   isLink: linkURL != nil))
                prefix = ""
            }
            for link in links {
                guard let full = Range(link.range, in: content),
                      let label = Range(link.range(at: 1), in: content),
                      let url = Range(link.range(at: 2), in: content) else { continue }
                append(String(content[position..<full.lowerBound]))
                append(String(content[label]), linkURL: String(content[url]))
                position = full.upperBound
            }
            append(String(content[position...]))
            if !prefix.isEmpty, let last = result.popLast() {
                result.append(Part(text: last.text, preserveFormatting: last.preserveFormatting,
                                   prefix: last.prefix, suffix: last.suffix + prefix, isLink: last.isLink))
            }
        }
        guard !result.isEmpty else { return nil }
        parts = result
    }

    public func assemble(_ translations: [String]) -> String {
        precondition(translations.count == parts.count)
        return zip(parts, translations).map { part, translation in
            let value = part.isLink ? translation.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "[", with: "\\[")
                .replacingOccurrences(of: "]", with: "\\]") : translation
            return part.prefix + value + part.suffix
        }.joined()
    }
}

private extension NSRegularExpression {
    func split(_ text: String) -> [String] {
        var result: [String] = []
        var position = text.startIndex
        for match in matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result.append(String(text[position..<range.lowerBound]))
            position = range.upperBound
        }
        result.append(String(text[position...]))
        return result
    }
}
