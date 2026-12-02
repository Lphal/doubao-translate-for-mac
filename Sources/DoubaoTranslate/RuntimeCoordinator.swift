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
