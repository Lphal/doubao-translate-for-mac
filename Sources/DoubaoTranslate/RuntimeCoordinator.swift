import AppKit
import DoubaoTranslateCore

@MainActor
final class RuntimeCoordinator {
    static let shared = RuntimeCoordinator()

    let model = AppModel.shared

    private lazy var panels = SelectionPanels()
    private lazy var selection = SelectionCoordinator(panels: panels)
    private lazy var hotKeyManager = GlobalHotKeyManager { [weak self] in
        self?.translateCurrentSelection()
    }
    private var didStart = false

    func start() {
        guard !didStart else {
            return
        }
        didStart = true
        selection.start(model: model)
        hotKeyManager.register(model.shortcutOption)
        model.bootstrap()
    }

    func reloadGlobalShortcut() {
        hotKeyManager.register(model.shortcutOption)
    }

    /// 系统休眠、会话切换后重新注册快捷键并刷新权限，避免 Carbon 注册或
    /// Accessibility 状态停留在激活前的旧值。
    func recoverAfterActivation() {
        hotKeyManager.register(model.shortcutOption)
        model.refreshAccessibilityPermission()
    }

    func translateCurrentSelection() {
        selection.translateCurrentSelection()
    }

    func translateClipboard() {
        selection.translateClipboard()
    }

    func hideSelectionPanels() {
        selection.hidePanels()
    }

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }
    }
}
