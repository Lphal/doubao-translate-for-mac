import AppKit
import Carbon
import Combine
import DoubaoTranslateCore
import os

@MainActor
final class SelectionCoordinator {
    private weak var model: AppModel?
    private var globalMouseMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastMouseDownPoint: NSPoint?
    private var pendingCaptureTask: Task<Void, Never>?
    private var authWaitTask: Task<Void, Never>?
    private var formattingTask: Task<Void, Never>?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "DoubaoTranslate", category: "Selection")
    private var lastCapture: SelectionCapture?
    private var lastCaptureProcessID: pid_t?
    private let panels: SelectionPanels

    init(panels: SelectionPanels) {
        self.panels = panels
    }

    /// 结果面板固定后只能手动关闭（点 X 或菜单里的隐藏命令）；
    /// 未固定时保持悬浮，但点击其他窗口会自动关闭。
    private var isResultPanelPinned: Bool {
        UserDefaults.standard.object(forKey: "pinSelectionPanelOnTop") as? Bool ?? true
    }

    /// 划词总开关与黑名单只影响自动弹泡；快捷键/菜单的显式翻译不受限。
    private var isAutoSelectionEnabled: Bool {
        guard let model, model.selectionTranslationEnabled else {
            return false
        }
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return true
        }
        return !model.selectionBlacklist.contains { $0.bundleID == bundleID }
    }

    func start(model: AppModel) {
        guard self.model == nil else {
            return
        }
        self.model = model
        panels.onTranslateRequested = { [weak self] capture in
            self?.translate(capture: capture, showResultImmediately: true)
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseUp(clickCount: event.clickCount)
            }
        }

        // 记录按下位置：⌘C 兜底只允许拖选/双击这类“选择手势”触发，
        // 避免纯单击误触（VS Code 空选区按 ⌘C 会复制光标所在行）。
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let point = NSEvent.mouseLocation
                self.lastMouseDownPoint = point
                if !self.panels.contains(point) {
                    self.lastCapture = nil
                    self.lastCaptureProcessID = nil
                }
            }
        }

        // 全局监听收不到本应用内的事件，这里补一个本地监听：
        // 未固定时，点击本应用其他窗口（主窗口/设置）也关闭结果面板。
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard
                    let self,
                    !self.isResultPanelPinned,
                    let window = event.window,
                    window.canBecomeMain,
                    !self.panels.isResultWindow(window)
                else {
                    return
                }
                self.panels.hideResult()
            }
            return event
        }

        // 全局监听覆盖其他应用，本地监听覆盖豆包翻译自身；均不拦截按键。
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            Task { @MainActor in
                self?.hideBubbleOnKeyPress(event)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.hideBubbleOnKeyPress(event)
            }
            return event
        }
    }

    func stop() {
        pendingCaptureTask?.cancel()
        authWaitTask?.cancel()
        formattingTask?.cancel()
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        globalMouseMonitor = nil
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
        }
        globalMouseDownMonitor = nil
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
        localMouseMonitor = nil
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
        }
        globalKeyMonitor = nil
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
        localKeyMonitor = nil
    }

    func translateCurrentSelection() {
        Task { [weak self] in
            guard let self else { return }
            let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let previous = self.lastCapture
            let previousProcessID = self.lastCaptureProcessID
            guard let capture = await SelectionReader.captureWithFallback() else { return }
            let anchor: NSRect
            if let previous, let processID, processID == previousProcessID,
               self.lastCapture == previous, self.lastCaptureProcessID == processID,
               processID == NSWorkspace.shared.frontmostApplication?.processIdentifier,
               previous.text == capture.text {
                anchor = previous.anchor
            } else {
                anchor = capture.anchor
            }
            let resolved = SelectionCapture(
                text: capture.text,
                anchor: anchor,
                formattedText: capture.formattedText
            )
            self.translate(capture: resolved, showResultImmediately: true)
        }
    }

    func translateClipboard() {
        guard let capture = SelectionReader.clipboardCapture(includeFormatting: model?.richTextEnabled == true) else {
            return
        }
        translate(capture: capture, showResultImmediately: true)
    }

    func hidePanels() {
        pendingCaptureTask?.cancel()
        if formattingTask != nil {
            model?.cancelSelectionPreparation()
        }
        formattingTask?.cancel()
        formattingTask = nil
        authWaitTask?.cancel()
        panels.hideAll()
        lastCapture = nil
        lastCaptureProcessID = nil
    }

    private func hideBubbleOnKeyPress(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != SelectionReader.simulatedCopyEventTag
        else { return }

        if event.type == .keyDown && !isTranslationShortcut(event) {
            lastCapture = nil
            lastCaptureProcessID = nil
        }
        guard panels.isBubbleVisible else { return }

        if event.type == .flagsChanged {
            // flagsChanged 同时报告按下与松开；只在修饰键按下时隐藏。
            let flag: NSEvent.ModifierFlags
            switch event.keyCode {
            case 54, 55: flag = .command
            case 56, 60: flag = .shift
            case 58, 61: flag = .option
            case 59, 62: flag = .control
            case 63: flag = .function
            case 57: flag = .capsLock
            default: return
            }
            guard event.keyCode == 57 || event.modifierFlags.contains(flag) else { return }
        }

        pendingCaptureTask?.cancel()
        pendingCaptureTask = nil
        panels.hideBubble()
    }

    private func isTranslationShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch model?.shortcutOption {
        case .optionD:
            return event.keyCode == kVK_ANSI_D && modifiers == .option
        case .controlOptionT:
            return event.keyCode == kVK_ANSI_T && modifiers == [.control, .option]
        case .commandShiftT:
            return event.keyCode == kVK_ANSI_T && modifiers == [.command, .shift]
        case .disabled, nil:
            return false
        }
    }

    private func handleMouseUp(clickCount: Int) {
        let mouseLocation = NSEvent.mouseLocation
        if panels.contains(mouseLocation) {
            return
        }
        if !panels.isBubbleVisible && !isResultPanelPinned {
            panels.hideAll()
        }

        pendingCaptureTask?.cancel()
        let isSelectionGesture = clickCount >= 2 || (lastMouseDownPoint.map {
            hypot($0.x - mouseLocation.x, $0.y - mouseLocation.y) >= 3
        } ?? false)
        guard isSelectionGesture, isAutoSelectionEnabled else {
            panels.hideBubble()
            lastCapture = nil
            lastCaptureProcessID = nil
            return
        }

        pendingCaptureTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else {
                return
            }
            let started = ContinuousClock.now
            let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard
                let capture = await SelectionReader.captureWithFallback(
                    preferredAnchor: mouseLocation
                )
            else {
                guard !Task.isCancelled else { return }
                self.lastCapture = nil
                self.lastCaptureProcessID = nil
                self.panels.hideBubble()
                return
            }
            guard !Task.isCancelled else { return }
            guard processID == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            self.logger.info("选区读取耗时 \(String(describing: started.duration(to: .now)), privacy: .public)")
            if capture == self.lastCapture, self.panels.isBubbleVisible {
                return
            }
            self.lastCapture = capture
            self.lastCaptureProcessID = processID
            self.panels.showBubble(for: capture)
        }
    }

    private func translate(capture: SelectionCapture, showResultImmediately: Bool) {
        guard let model else {
            return
        }
        panels.hideBubble()
        formattingTask?.cancel()
        authWaitTask?.cancel()

        if model.authState == .checking {
            // 启动时的登录检查尚未完成：等检查结束再决定，避免误弹登录框。
            authWaitTask?.cancel()
            authWaitTask = Task { [weak self, weak model] in
                await model?.waitForBootstrap()
                guard let self, let model, !Task.isCancelled else {
                    return
                }
                if model.authState.isSignedIn {
                    self.translate(capture: capture, showResultImmediately: showResultImmediately)
                } else {
                    RuntimeCoordinator.shared.openMainWindow()
                    model.showLogin()
                }
            }
            return
        }

        if !model.authState.isSignedIn {
            RuntimeCoordinator.shared.openMainWindow()
            model.showLogin()
            return
        }

        // 富文本补全可能涉及浏览器辅助功能或剪贴板兜底，先让结果窗口出现，
        // 避免这段准备时间被误认为快捷键没有响应。
        if showResultImmediately {
            model.prepareSelectionTranslation(capture.text)
            panels.showResult(
                relativeTo: capture.anchor,
                model: model
            )
        }

        formattingTask = Task { [weak self, weak model] in
            guard let model, !Task.isCancelled else {
                return
            }
            let started = ContinuousClock.now
            let enrichedCapture = model.richTextEnabled ? await SelectionReader.enrichFormatting(capture) : capture
            guard !Task.isCancelled else {
                return
            }
            self?.logger.info("富文本准备耗时 \(String(describing: started.duration(to: .now)), privacy: .public)")
            self?.formattingTask = nil
            model.translateSelection(
                enrichedCapture.text,
                formattedText: enrichedCapture.formattedText
            )
        }
    }
}
