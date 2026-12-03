import AppKit
import SwiftUI

struct SelectableText: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    var isMarkdown = false
    /// 最大可见高度：文本不超过该高度时视图随内容撑高，超过后固定高度并在内部滚动。
    /// nil 表示不参与自适应，由外层布局决定尺寸（保持铺满外框的旧行为）。
    var maxVisibleHeight: CGFloat? = nil

    func makeNSView(context: Context) -> AutoHeightTextView {
        let view = AutoHeightTextView()
        view.maxVisibleHeight = maxVisibleHeight
        view.setText(
            text,
            font: .systemFont(ofSize: fontSize),
            isMarkdown: isMarkdown
        )
        return view
    }

    func updateNSView(_ view: AutoHeightTextView, context: Context) {
        view.maxVisibleHeight = maxVisibleHeight
        view.setText(
            text,
            font: .systemFont(ofSize: fontSize),
            isMarkdown: isMarkdown
        )
    }
}

/// 按指定行数换算最大可见高度，与 `SelectableText` 的实际排版行高一致。
enum TextLineMetrics {
    static func maxVisibleHeight(forLines lines: Int, fontSize: CGFloat) -> CGFloat {
        let lineHeight = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: fontSize))
        return (lineHeight * CGFloat(lines)).rounded(.up)
    }
}

enum TranslationTextLayout {
    static let resultFontSize: CGFloat = 15
    static let inputFontSize: CGFloat = 14

    static func resultMaxVisibleHeight(lines: Int) -> CGFloat {
        TextLineMetrics.maxVisibleHeight(
            forLines: lines,
            fontSize: resultFontSize
        )
    }

    static func inputMaxVisibleHeight(lines: Int) -> CGFloat {
        TextLineMetrics.maxVisibleHeight(
            forLines: lines,
            fontSize: inputFontSize
        )
    }
}

/// 高度随内容自适应的可选文本滚动视图。
/// 设置 `maxVisibleHeight` 后，内容在限制内撑高；超出时固定高度并可滚动。
final class AutoHeightTextView: NSScrollView {
    var maxVisibleHeight: CGFloat? {
        didSet {
            guard maxVisibleHeight != oldValue else { return }
            invalidateIntrinsicContentSize()
            refreshSizing()
        }
    }

    private let textView = NSTextView()
    private var measuredVisibleHeight: CGFloat = 0
    private var currentText = ""
    private var currentFont: NSFont?
    private var currentMarkdown = false
    // 独立于显示视图的测高排版器：避免文档视图尚未布局时量到 0 高度。
    private let measuringStorage = NSTextStorage()
    private let measuringLayoutManager = NSLayoutManager()
    private let measuringContainer = NSTextContainer(
        size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    )

    init() {
        super.init(frame: .zero)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        // 未设置上限时不提供固有高度，交给 SwiftUI 外框决定（输入翻译窗口的旧布局）。
        guard maxVisibleHeight != nil else {
            return NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
        }
        return NSSize(width: NSView.noIntrinsicMetric, height: measuredVisibleHeight)
    }

    override func layout() {
        super.layout()
        refreshSizing()
    }

    func setText(_ text: String, font: NSFont, isMarkdown: Bool) {
        guard
            text != currentText ||
            font != currentFont ||
            isMarkdown != currentMarkdown
        else {
            return
        }

        currentText = text
        currentFont = font
        currentMarkdown = isMarkdown

        let attributed: NSAttributedString
        if isMarkdown,
           let rendered = MarkdownTextRenderer.attributedString(
               from: text,
               fontSize: font.pointSize
           ) {
            attributed = rendered
        } else {
            attributed = NSAttributedString(
                string: text,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.labelColor
                ]
            )
        }
        textView.textStorage?.setAttributedString(attributed)
        refreshSizing()
    }

    private func configure() {
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        borderType = .noBorder

        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.delegate = self
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textColor = .labelColor
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        documentView = textView

        measuringContainer.widthTracksTextView = false
        measuringContainer.lineFragmentPadding = 0
        measuringLayoutManager.addTextContainer(measuringContainer)
        measuringStorage.addLayoutManager(measuringLayoutManager)
    }

    private func refreshSizing() {
        let width = contentSize.width
        guard width > 0 else {
            return
        }

        // 同步文档视图宽度，保证显示排版与测量宽度一致。
        if textView.frame.width != width {
            textView.frame.size.width = width
        }

        measuringStorage.setAttributedString(textView.attributedString())
        measuringContainer.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        measuringLayoutManager.ensureLayout(for: measuringContainer)
        let usedHeight = measuringLayoutManager.usedRect(for: measuringContainer)
            .height.rounded(.up)
        let visibleHeight = min(usedHeight, maxVisibleHeight ?? usedHeight)
        // 文档视图保持完整文本高度，超出可见区时才能滚动。
        let documentHeight = max(usedHeight, contentSize.height)

        if textView.frame.height != documentHeight {
            textView.frame.size.height = documentHeight
        }

        if maxVisibleHeight != nil, visibleHeight != measuredVisibleHeight {
            measuredVisibleHeight = visibleHeight
            invalidateIntrinsicContentSize()
        }
    }
}

extension AutoHeightTextView: NSTextViewDelegate {
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let url: URL?
        if let resolved = link as? URL {
            url = resolved
        } else if let string = link as? String {
            url = URL(string: string)
        } else {
            url = nil
        }
        guard let url else {
            return false
        }
        NSWorkspace.shared.open(url)
        return true
    }
}
