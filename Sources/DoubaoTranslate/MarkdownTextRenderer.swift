import AppKit
import Foundation

enum MarkdownTextRenderer {
    static func attributedString(
        from markdown: String,
        fontSize: CGFloat
    ) -> NSAttributedString? {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: markdown, options: options) else {
            return nil
        }

        let output = NSMutableAttributedString()
        var previousIntent: PresentationIntent?

        for run in parsed.runs {
            let text = String(parsed[run.range].characters)
            guard !text.isEmpty else {
                continue
            }

            let block = BlockStyle(
                intent: run.presentationIntent,
                baseFontSize: fontSize
            )
            let startsNewBlock = output.length == 0 || run.presentationIntent != previousIntent

            if startsNewBlock, output.length > 0, !output.string.hasSuffix("\n") {
                output.append(
                    NSAttributedString(
                        string: "\n",
                        attributes: block.paragraphAttributes
                    )
                )
            }

            if startsNewBlock, !block.prefix.isEmpty {
                output.append(
                    NSAttributedString(
                        string: block.prefix,
                        attributes: block.prefixAttributes
                    )
                )
            }

            output.append(
                NSAttributedString(
                    string: text,
                    attributes: block.attributes(for: run)
                )
            )
            previousIntent = run.presentationIntent
        }

        guard output.length > 0 else {
            return nil
        }
        return output
    }

    static func plainText(from markdown: String, fontSize: CGFloat = 15) -> String {
        guard let rendered = attributedString(from: markdown, fontSize: fontSize) else {
            return markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lines = rendered.string
            .components(separatedBy: .newlines)
            .map { line -> String in
                line.replacingOccurrences(
                    of: #"^\s*(?:[•│]|\d+\.)\s+"#,
                    with: "",
                    options: .regularExpression
                )
            }
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct BlockStyle {
    let kind: BlockKind
    let baseFontSize: CGFloat

    init(intent: PresentationIntent?, baseFontSize: CGFloat) {
        self.kind = BlockKind(intent: intent)
        self.baseFontSize = baseFontSize
    }

    var prefix: String {
        switch kind {
        case .paragraph, .heading, .codeBlock:
            ""
        case .unorderedList:
            "• "
        case let .orderedList(ordinal):
            "\(ordinal). "
        case .blockQuote:
            "│ "
        }
    }

    var paragraphAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: foregroundColor,
            .paragraphStyle: paragraphStyle
        ]
    }

    var prefixAttributes: [NSAttributedString.Key: Any] {
        var attributes = paragraphAttributes
        if case .blockQuote = kind {
            attributes[.foregroundColor] = NSColor.secondaryLabelColor
        }
        return attributes
    }

    func attributes(for run: AttributedString.Runs.Run) -> [NSAttributedString.Key: Any] {
        var attributes = paragraphAttributes
        var resolvedFont = font
        let inline = run.inlinePresentationIntent

        if inline?.contains(.code) == true, case .codeBlock = kind {
            resolvedFont = NSFont.monospacedSystemFont(
                ofSize: max(12, baseFontSize - 1),
                weight: .regular
            )
        } else if inline?.contains(.code) == true {
            resolvedFont = NSFont.monospacedSystemFont(
                ofSize: max(12, baseFontSize - 1),
                weight: .regular
            )
            attributes[.backgroundColor] = NSColor.labelColor.withAlphaComponent(0.06)
        }

        if inline?.contains(.stronglyEmphasized) == true {
            resolvedFont = NSFontManager.shared.convert(
                resolvedFont,
                toHaveTrait: .boldFontMask
            )
        }
        if inline?.contains(.emphasized) == true {
            resolvedFont = NSFontManager.shared.convert(
                resolvedFont,
                toHaveTrait: .italicFontMask
            )
        }

        attributes[.font] = resolvedFont
        if let link = run.link {
            attributes[.link] = link
            attributes[.foregroundColor] = NSColor.linkColor
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if inline?.contains(.strikethrough) == true {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attributes
    }

    private var font: NSFont {
        let size: CGFloat
        let weight: NSFont.Weight
        switch kind {
        case .heading(let level):
            let scale: CGFloat
            switch level {
            case 1:
                scale = 1.34
            case 2:
                scale = 1.20
            case 3:
                scale = 1.10
            default:
                scale = 1.04
            }
            size = (baseFontSize * scale).rounded()
            weight = .semibold
        case .codeBlock:
            return NSFont.monospacedSystemFont(
                ofSize: max(12, baseFontSize - 1),
                weight: .regular
            )
        case .paragraph, .unorderedList, .orderedList, .blockQuote:
            size = baseFontSize
            weight = .regular
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    private var foregroundColor: NSColor {
        if case .blockQuote = kind {
            return .secondaryLabelColor
        }
        return .labelColor
    }

    private var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2

        switch kind {
        case .heading:
            style.paragraphSpacing = 5
            style.paragraphSpacingBefore = 6
        case .paragraph:
            style.paragraphSpacing = 7
        case .unorderedList, .orderedList:
            style.paragraphSpacing = 3
            style.headIndent = 18
            style.firstLineHeadIndent = 0
            style.tabStops = [
                NSTextTab(textAlignment: .left, location: 18)
            ]
        case .blockQuote:
            style.paragraphSpacing = 5
            style.headIndent = 14
            style.firstLineHeadIndent = 0
        case .codeBlock:
            style.lineSpacing = 3
            style.paragraphSpacing = 8
            style.headIndent = 9
            style.firstLineHeadIndent = 9
        }
        return style
    }
}

private enum BlockKind {
    case paragraph
    case heading(level: Int)
    case unorderedList
    case orderedList(ordinal: Int)
    case blockQuote
    case codeBlock

    init(intent: PresentationIntent?) {
        guard let components = intent?.components else {
            self = .paragraph
            return
        }

        var isBlockQuote = false
        var listOrdinal: Int?
        var isUnorderedList = false
        var isOrderedList = false

        for component in components {
            switch component.kind {
            case let .header(level):
                self = .heading(level: level)
                return
            case .codeBlock:
                self = .codeBlock
                return
            case let .listItem(ordinal):
                listOrdinal = ordinal
            case .unorderedList:
                isUnorderedList = true
            case .orderedList:
                isOrderedList = true
            case .blockQuote:
                isBlockQuote = true
            default:
                continue
            }
        }

        if isOrderedList, let listOrdinal {
            self = .orderedList(ordinal: listOrdinal)
        } else if isUnorderedList {
            self = .unorderedList
        } else if isBlockQuote {
            self = .blockQuote
        } else {
            self = .paragraph
        }
    }
}
