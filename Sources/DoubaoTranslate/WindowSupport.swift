import AppKit
import SwiftUI

/// 读取 SwiftUI 视图所在的 NSWindow。自身不参与鼠标命中，不会挡住内容点击。
struct WindowAccessor: NSViewRepresentable {
    var onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView(frame: .zero)
        DispatchQueue.main.async { onResolve(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { onResolve(view.window) }
    }

    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// 无边框窗口的拖拽区：按住该区域可移动窗口，悬停时显示抓手光标。
/// 只应放在没有交互控件的区域（控件不会被这只 NSView 挡住，但同区域点击会变成拖拽）。
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragView(frame: .zero)
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        // 应用不在前台时，第一次点击也要能直接开始拖拽。
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            // borderless + nonactivating 的 NSPanel 不会走 mouseDownCanMoveWindow
            // 的拖窗循环，这里直接用官方的窗口拖拽会话把窗口跟着鼠标移动。
            window?.performDrag(with: event)
            // 拖拽自由落点可能落在半个像素上，结束后对齐，保证发丝边框清晰。
            window?.alignToPixelGrid()
        }
    }
}

extension NSWindow {
    /// 把窗口原点对齐到物理像素网格：0.5pt 的细边框恰好占满 1 个物理像素，
    /// 不会因亚像素偏移被抗锯齿摊成模糊的两像素。
    func alignToPixelGrid() {
        let scale = backingScaleFactor
        guard scale > 0 else { return }
        var frame = self.frame
        let x = (frame.origin.x * scale).rounded() / scale
        let y = (frame.origin.y * scale).rounded() / scale
        guard x != frame.origin.x || y != frame.origin.y else { return }
        frame.origin = NSPoint(x: x, y: y)
        setFrame(frame, display: true)
    }
}
