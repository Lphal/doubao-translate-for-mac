import AppKit
import SwiftUI

struct AutoHeightTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var formattedText: String?
    @Binding var isFocused: Bool
    let fontSize: CGFloat
    let maxVisibleHeight: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> AutoHeightEditingTextView {
        let view = AutoHeightEditingTextView()
        view.maxVisibleHeight = maxVisibleHeight
        view.configure(font: .systemFont(ofSize: fontSize))
        view.setText(text)
        view.textView.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: AutoHeightEditingTextView, context: Context) {
        context.coordinator.parent = self
        view.maxVisibleHeight = maxVisibleHeight
        view.configure(font: .systemFont(ofSize: fontSize))
        view.setText(text)

        guard isFocused else {
            return
        }
        guard !view.isEditing else {
            return
        }
        DispatchQueue.main.async {
            view.focus()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AutoHeightTextEditor

        init(parent: AutoHeightTextEditor) {
            self.parent = parent
        }

        func textDidBeginEditing(_ notification: Notification) {
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else {
                return
            }
            let text = textView.string
            if parent.text != text {
                parent.text = text
            }
            let markdown = SelectionRichText.markdown(
                from: textView.attributedString(),
                matching: text
            )
            if parent.formattedText != markdown {
                parent.formattedText = markdown
            }
        }
    }
}

final class AutoHeightEditingTextView: NSScrollView {
    var maxVisibleHeight: CGFloat = 0 {
        didSet {
            guard maxVisibleHeight != oldValue else {
                return
            }
            invalidateIntrinsicContentSize()
            refreshSizing()
        }
    }

    fileprivate let textView = NSTextView()
    private var currentFont: NSFont?
    private var measuredVisibleHeight: CGFloat = 0
    private let measuringStorage = NSTextStorage()
    private let measuringLayoutManager = NSLayoutManager()
    private let measuringContainer = NSTextContainer(
        size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    )

    var isEditing: Bool {
        window?.firstResponder === textView
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureScrollView()
        configureTextView()
        configureMeasurement()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: measuredVisibleHeight)
    }

    override func layout() {
        super.layout()
        refreshSizing()
    }

    func configure(font: NSFont) {
        guard currentFont != font else {
            return
        }
        currentFont = font
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
        refreshSizing()
    }

    func setText(_ text: String) {
        guard textView.string != text, !textView.hasMarkedText() else {
            return
        }
        let selection = textView.selectedRange()
        textView.string = text
        textView.setFont(
            currentFont ?? .systemFont(ofSize: 14),
            range: NSRange(location: 0, length: text.utf16.count)
        )
        textView.setTextColor(
            .labelColor,
            range: NSRange(location: 0, length: text.utf16.count)
        )
        textView.setSelectedRange(
            NSRange(
                location: min(selection.location, text.utf16.count),
                length: 0
            )
        )
        refreshSizing()
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    private func configureScrollView() {
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        borderType = .noBorder
    }

    private func configureTextView() {
        textView.drawsBackground = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        documentView = textView
    }

    private func configureMeasurement() {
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

        if textView.frame.width != width {
            textView.frame.size.width = width
        }

        measuringStorage.setAttributedString(textView.attributedString())
        measuringContainer.containerSize = NSSize(
            width: width,
            height: .greatestFiniteMagnitude
        )
        measuringLayoutManager.ensureLayout(for: measuringContainer)
        let usedHeight = measuringLayoutManager.usedRect(for: measuringContainer)
            .height.rounded(.up)
        let visibleHeight = min(usedHeight, maxVisibleHeight)
        let documentHeight = max(usedHeight, contentSize.height)

        if textView.frame.height != documentHeight {
            textView.frame.size.height = documentHeight
        }
        if visibleHeight != measuredVisibleHeight {
            measuredVisibleHeight = visibleHeight
            invalidateIntrinsicContentSize()
        }
    }
}
