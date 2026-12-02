import AppKit
import SwiftUI

struct SelectableText: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    /// 最大可见高度：文本不超过该高度时视图随内容撑高，超过后固定高度并在内部滚动。
    /// nil 表示不参与自适应，由外层布局决定尺寸（保持铺满外框的旧行为）。
    var maxVisibleHeight: CGFloat? = nil

    func makeNSView(context: Context) -> AutoHeightTextView {
        let view = AutoHeightTextView()
        view.maxVisibleHeight = maxVisibleHeight
        view.setText(text, font: .systemFont(ofSize: fontSize))
        return view
    }

    func updateNSView(_ view: AutoHeightTextView, context: Context) {
        view.maxVisibleHeight = maxVisibleHeight
        view.setText(text, font: .systemFont(ofSize: fontSize))
    }
}

/// 按指定行数换算最大可见高度，与 `SelectableText` 的实际排版行高一致。
enum TextLineMetrics {
    static func maxVisibleHeight(forLines lines: Int, fontSize: CGFloat) -> CGFloat {
        let lineHeight = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: fontSize))
        return (lineHeight * CGFloat(lines)).rounded(.up)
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

    func setText(_ text: String, font: NSFont) {
        var changed = false
        if textView.string != text {
            textView.string = text
            changed = true
        }
        if textView.font != font {
            textView.font = font
            changed = true
        }
        if changed {
            refreshSizing()
        }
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
        textView.isRichText = false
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
        guard width > 0, let font = textView.font else {
            return
        }

        // 同步文档视图宽度，保证显示排版与测量宽度一致。
        if textView.frame.width != width {
            textView.frame.size.width = width
        }

        measuringStorage.setAttributedString(
            NSAttributedString(string: textView.string, attributes: [.font: font])
        )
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
