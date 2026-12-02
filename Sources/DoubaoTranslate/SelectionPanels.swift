import AppKit
import SwiftUI

@MainActor
final class SelectionPanels {
    var onTranslateRequested: ((SelectionCapture) -> Void)?

    private let bubblePanel: NSPanel
    private let resultPanel: NSPanel
    private let bubbleHostingView: NSHostingView<SelectionBubbleView>
    private let resultHostingView: AutoSizingHostingView<SelectionResultPanelView>
    private var currentCapture: SelectionCapture?

    var isBubbleVisible: Bool {
        bubblePanel.isVisible
    }

    init() {
        bubblePanel = Self.makePanel(size: NSSize(width: 34, height: 34))
        resultPanel = Self.makePanel(size: NSSize(width: 420, height: 320))

        bubbleHostingView = NSHostingView(rootView: SelectionBubbleView(onTap: {}))
        bubblePanel.contentView = bubbleHostingView

        let hostingView = AutoSizingHostingView(rootView: SelectionResultPanelView())
        resultHostingView = hostingView
        resultPanel.contentView = hostingView
        hostingView.onContentSizeChange = { [weak self] size in
            self?.resizeResultPanel(to: size)
        }
    }

    func showBubble(for capture: SelectionCapture) {
        currentCapture = capture
        bubbleHostingView.rootView = SelectionBubbleView { [weak self] in
            guard let self, let currentCapture else {
                return
            }
            onTranslateRequested?(currentCapture)
        }
        let size = bubblePanel.frame.size
        let origin = Self.bubbleOrigin(relativeTo: capture.anchor, size: size)
        bubblePanel.setFrameOrigin(origin)
        bubblePanel.alignToPixelGrid()
        bubblePanel.orderFrontRegardless()
    }

    func showResult(relativeTo anchor: NSRect, model: AppModel) {
        resultHostingView.rootView = SelectionResultPanelView(
            model: model,
            onClose: { [weak self] in self?.resultPanel.orderOut(nil) }
        )
        // 先按当前内容确定初始尺寸（通常为加载态），结果返回后窗口再随内容撑高。
        resultHostingView.layoutSubtreeIfNeeded()
        let fittingSize = resultHostingView.fittingSize
        let size = fittingSize.height > 0 ? fittingSize : resultPanel.frame.size
        let origin = Self.clampedOrigin(
            for: NSPoint(x: anchor.minX, y: anchor.minY - size.height - 8),
            size: size
        )
        resultPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        resultPanel.alignToPixelGrid()
        resultPanel.orderFrontRegardless()
    }

    /// 内容高度变化时调整面板：顶边保持不动向下伸展，并确保不超出屏幕。
    private func resizeResultPanel(to size: NSSize) {
        guard resultPanel.isVisible, size.width > 0, size.height > 0 else {
            return
        }
        let oldFrame = resultPanel.frame
        guard abs(oldFrame.width - size.width) >= 0.5 ||
              abs(oldFrame.height - size.height) >= 0.5
        else {
            return
        }
        var frame = NSRect(
            x: oldFrame.minX,
            y: oldFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(oldFrame) }) ??
            NSScreen.main
        if let visibleFrame = screen?.visibleFrame {
            let margin: CGFloat = 8
            frame.origin.y = min(
                max(frame.origin.y, visibleFrame.minY + margin),
                visibleFrame.maxY - size.height - margin
            )
            frame.origin.x = min(
                max(frame.origin.x, visibleFrame.minX + margin),
                visibleFrame.maxX - size.width - margin
            )
        }
        resultPanel.setFrame(frame, display: true)
        resultPanel.alignToPixelGrid()
    }

    func hideBubble() {
        bubblePanel.orderOut(nil)
        currentCapture = nil
    }

    func hideResult() {
        resultPanel.orderOut(nil)
    }

    func hideAll() {
        bubblePanel.orderOut(nil)
        resultPanel.orderOut(nil)
        currentCapture = nil
    }

    func contains(_ point: NSPoint) -> Bool {
        (bubblePanel.isVisible && bubblePanel.frame.contains(point)) ||
            (resultPanel.isVisible && resultPanel.frame.contains(point))
    }

    func isResultWindow(_ window: NSWindow?) -> Bool {
        window != nil && window === resultPanel
    }

    private static func makePanel(size: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private static func clampedOrigin(for proposed: NSPoint, size: NSSize) -> NSPoint {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(proposed) }) ??
            NSScreen.main ??
            NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else {
            return proposed
        }
        let x = min(max(proposed.x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
        let y = min(max(proposed.y, visibleFrame.minY + 8), visibleFrame.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
    }

    private static func bubbleOrigin(relativeTo anchor: NSRect, size: NSSize) -> NSPoint {
        let gap: CGFloat = 9
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) ??
            NSScreen.main ??
            NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? .zero

        var origin: NSPoint
        if anchor.width <= 1 {
            origin = NSPoint(
                x: anchor.midX + gap,
                y: anchor.midY - size.height - gap
            )
        } else {
            origin = NSPoint(
                x: anchor.midX - size.width / 2,
                y: anchor.minY - size.height - gap
            )
            if origin.y < visibleFrame.minY + 8 {
                origin.y = anchor.maxY + gap
            }
        }

        let proposedRect = NSRect(origin: origin, size: size)
        if proposedRect.intersects(anchor.insetBy(dx: -2, dy: -2)) {
            origin.x = anchor.maxX + gap
            origin.y = anchor.midY - size.height / 2
        }
        return clampedOrigin(for: origin, size: size)
    }
}

/// 内容尺寸变化时回调的 NSHostingView，用于让无边框面板随 SwiftUI 内容自动调整窗口大小。
@MainActor
final class AutoSizingHostingView<Content: View>: NSHostingView<Content> {
    var onContentSizeChange: ((NSSize) -> Void)?

    private var lastReportedSize: NSSize?

    override func layout() {
        super.layout()
        let size = fittingSize
        guard size.width > 0, size.height > 0 else {
            return
        }
        if let lastReportedSize,
           abs(lastReportedSize.width - size.width) < 0.5,
           abs(lastReportedSize.height - size.height) < 0.5 {
            return
        }
        lastReportedSize = size
        onContentSizeChange?(size)
    }
}

@MainActor
struct SelectionBubbleView: View {
    let onTap: () -> Void
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Button(action: onTap) {
            Image(systemName: "translate")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
                .overlay {
                    // 与主窗口一致的细边框：1 物理像素宽，窗口原点对齐像素网格后为清晰单像素。
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(UITheme.windowBorder, lineWidth: 1 / displayScale)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("翻译")
        .padding(1)
    }
}
