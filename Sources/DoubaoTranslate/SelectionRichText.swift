import AppKit
import Foundation

enum SelectionRichText {
    static func markdown(
        from attributedText: NSAttributedString,
        matching selectedText: String
    ) -> String? {
        guard matchesSelection(attributedText.string, selectedText) else {
            return nil
        }
        return AttributedTextMarkdown.convert(attributedText)
    }

    /// AX 文本和剪贴板富文本对空白、换行、标题分隔符的处理可能不同。
    /// 先按可见文字内容比对，避免多段选区因此被误判为“不是同一段文本”。
    static func matchesSelection(_ lhs: String, _ rhs: String) -> Bool {
        let normalizedLHS = normalizedWhitespace(lhs)
        let normalizedRHS = normalizedWhitespace(rhs)
        if normalizedLHS == normalizedRHS {
            return true
        }

        let contentLHS = visibleContent(in: normalizedLHS)
        let contentRHS = visibleContent(in: normalizedRHS)
        return !contentLHS.isEmpty && contentLHS == contentRHS
    }

    static func attributedString(fromRTF data: Data) -> NSAttributedString? {
        try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        )
    }

    static func attributedString(fromHTML data: Data) -> NSAttributedString? {
        try? NSAttributedString(
            data: data,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue
            ],
            documentAttributes: nil
        )
    }

    static func attributedString(from pasteboard: NSPasteboard) -> NSAttributedString? {
        if let rtf = pasteboard.data(forType: .rtf),
           let attributed = attributedString(fromRTF: rtf) {
            return attributed
        }
        if let html = pasteboard.data(forType: .html),
           let attributed = attributedString(fromHTML: html) {
            return attributed
        }
        return nil
    }

    private static func normalizedWhitespace(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"[\u{200B}-\u{200D}\u{FEFF}]"#,
            with: "",
            options: .regularExpression
        )
        .replacingOccurrences(
            of: "#",
            with: " "
        )
        .replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func visibleContent(in text: String) -> String {
        text.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }
}

private enum AttributedTextMarkdown {
    private struct Conversion {
        var parts: [String] = []
        var hasFormatting = false
    }

    static func convert(_ attributed: NSAttributedString) -> String? {
        let source = attributed.string as NSString
        guard source.length > 0 else {
            return nil
        }

        let bodyFontSize = inferredBodyFontSize(in: attributed)
        var conversion = Conversion()
        var paragraphCount = 0

        source.enumerateSubstrings(
            in: NSRange(location: 0, length: source.length),
            options: [.byParagraphs, .substringNotRequired]
        ) { _, _, enclosingRange, _ in
            let paragraph = trimmedParagraphRange(
                enclosingRange,
                in: attributed
            )
            guard paragraph.length > 0 else {
                return
            }

            paragraphCount += 1
            let rendered = renderParagraph(
                paragraph,
                attributed: attributed,
                source: source,
                bodyFontSize: bodyFontSize
            )
            guard !rendered.text.isEmpty else {
                return
            }
            conversion.parts.append(rendered.text)
            conversion.hasFormatting = conversion.hasFormatting || rendered.hasFormatting
        }

        guard !conversion.parts.isEmpty else {
            return nil
        }
        guard conversion.hasFormatting || paragraphCount > 1 else {
            return nil
        }
        return conversion.parts.joined(separator: "\n\n")
    }

    private static func renderParagraph(
        _ range: NSRange,
        attributed: NSAttributedString,
        source: NSString,
        bodyFontSize: CGFloat
    ) -> (text: String, hasFormatting: Bool) {
        let leadingIndex = firstNonWhitespaceIndex(in: range, source: source)
        guard leadingIndex != NSNotFound else {
            return ("", false)
        }

        let attributes = attributed.attributes(at: leadingIndex, effectiveRange: nil)
        let font = attributes[.font] as? NSFont
        let paragraphStyle = attributes[.paragraphStyle] as? NSParagraphStyle
        let isBold = font.map(isBoldFont) ?? false
        let headingLevel = headingLevel(
            fontSize: font?.pointSize ?? bodyFontSize,
            bodyFontSize: bodyFontSize,
            isBold: isBold
        )

        if headingLevel > 0 {
            let body = renderInlineAttributes(
                range,
                attributed: attributed,
                source: source
            )
            return (
                String(repeating: "#", count: headingLevel) + " " + body.text,
                true
            )
        }

        let list = listPrefix(paragraphStyle)
        if list != nil {
            let body = renderInlineAttributes(
                range,
                attributed: attributed,
                source: source
            )
            return ((list?.prefix ?? "") + body.text, true)
        }

        let body = renderInlineAttributes(
            range,
            attributed: attributed,
            source: source
        )
        return (body.text, body.hasFormatting)
    }

    private static func renderInlineAttributes(
        _ range: NSRange,
        attributed: NSAttributedString,
        source: NSString
    ) -> (text: String, hasFormatting: Bool) {
        var parts: [String] = []
        var hasFormatting = false

        attributed.enumerateAttributes(in: range) { attributes, runRange, _ in
            guard runRange.length > 0 else {
                return
            }

            let raw = source.substring(with: runRange)
            guard !raw.isEmpty else {
                return
            }

            let font = attributes[.font] as? NSFont
            let bold = font.map(isBoldFont) ?? false
            let italic = font.map(isItalicFont) ?? false
            let monospaced = font.map(isMonospacedFont) ?? false
            let link = attributes[.link] as? URL

            hasFormatting = hasFormatting || bold || italic || monospaced || link != nil

            var text = raw
            if monospaced {
                text = inlineCode(raw)
            } else {
                text = escapeMarkdown(raw)
            }

            if link != nil {
                text = linkText(text, url: link)
            }
            if italic && bold {
                text = "***\(text)***"
            } else if bold {
                text = "**\(text)**"
            } else if italic {
                text = "*\(text)*"
            }
            parts.append(text)
        }

        return (parts.joined(), hasFormatting)
    }

    private static func inferredBodyFontSize(in attributed: NSAttributedString) -> CGFloat {
        var weights: [Int: Int] = [:]
        attributed.enumerateAttribute(
            .font,
            in: NSRange(location: 0, length: attributed.length)
        ) { value, range, _ in
            guard let font = value as? NSFont else {
                return
            }
            let substring = (attributed.string as NSString).substring(with: range)
            let visibleCount = substring.unicodeScalars.filter {
                !CharacterSet.whitespacesAndNewlines.contains($0)
            }.count
            guard visibleCount > 0 else {
                return
            }
            weights[Int(font.pointSize.rounded()), default: 0] += visibleCount
        }
        let dominant = weights.max { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key > rhs.key
            }
            return lhs.value < rhs.value
        }
        return CGFloat(dominant?.key ?? 13)
    }

    private static func headingLevel(
        fontSize: CGFloat,
        bodyFontSize: CGFloat,
        isBold: Bool
    ) -> Int {
        let ratio = bodyFontSize > 0 ? fontSize / bodyFontSize : 1
        if ratio >= 1.34 {
            return 1
        }
        if ratio >= 1.18 {
            return 2
        }
        if ratio >= 1.08, isBold {
            return 3
        }
        return 0
    }

    private static func listPrefix(_ style: NSParagraphStyle?) -> (prefix: String, list: NSTextList)? {
        guard let list = style?.textLists.last else {
            return nil
        }
        let marker = String(describing: list.markerFormat)
        if marker.contains("decimal") {
            return ("1. ", list)
        }
        return ("- ", list)
    }

    private static func trimmedParagraphRange(
        _ range: NSRange,
        in attributed: NSAttributedString
    ) -> NSRange {
        let source = attributed.string as NSString
        var lower = range.location
        var upper = range.location + range.length

        while lower < upper {
            let scalar = source.character(at: lower)
            guard scalar == 0x0A || scalar == 0x0D else {
                break
            }
            lower += 1
        }
        while upper > lower {
            let scalar = source.character(at: upper - 1)
            guard scalar == 0x0A || scalar == 0x0D else {
                break
            }
            upper -= 1
        }
        return NSRange(location: lower, length: upper - lower)
    }

    private static func firstNonWhitespaceIndex(
        in range: NSRange,
        source: NSString
    ) -> Int {
        for index in range.location..<(range.location + range.length) {
            let scalar = source.character(at: index)
            guard let unicode = UnicodeScalar(scalar),
                  CharacterSet.whitespacesAndNewlines.contains(unicode)
            else {
                return index
            }
        }
        return NSNotFound
    }

    private static func isBoldFont(_ font: NSFont) -> Bool {
        NSFontManager.shared.traits(of: font).contains(.boldFontMask)
    }

    private static func isItalicFont(_ font: NSFont) -> Bool {
        NSFontManager.shared.traits(of: font).contains(.italicFontMask)
    }

    private static func isMonospacedFont(_ font: NSFont) -> Bool {
        font.fontDescriptor.symbolicTraits.contains(.monoSpace)
    }

    private static func escapeMarkdown(_ text: String) -> String {
        var escaped = text
        for character in ["\\", "`", "*", "_", "[", "]", "<", ">"] {
            escaped = escaped.replacingOccurrences(of: character, with: "\\" + character)
        }
        return escaped
            .replacingOccurrences(of: "\n", with: "  \n")
    }

    private static func inlineCode(_ text: String) -> String {
        let longestRun = text
            .split(separator: "`", omittingEmptySubsequences: false)
            .map(\.count)
            .max() ?? 0
        let fence = String(repeating: "`", count: longestRun + 1)
        return "\(fence)\(text)\(fence)"
    }

    private static func linkText(_ text: String, url: URL?) -> String {
        guard let url else {
            return text
        }
        let destination = url.absoluteString
            .replacingOccurrences(of: ")", with: "\\)")
        return "[\(text)](\(destination))"
    }
}
