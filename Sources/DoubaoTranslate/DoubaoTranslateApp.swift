import AppKit
import SwiftUI

@main
@MainActor
struct DoubaoTranslateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel

    init() {
        _model = StateObject(wrappedValue: AppModel.shared)
    }

    var body: some Scene {
        Window("豆包翻译", id: "main") {
            MainWindowView()
                .environmentObject(model)
                .frame(minWidth: 460, minHeight: 470)
        }
        .defaultSize(width: 480, height: 500)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuContentView()
                .environmentObject(model)
        } label: {
            Text("译")
                .font(.system(size: 13, weight: .bold))
                .accessibilityLabel("豆包翻译")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        RuntimeCoordinator.shared.start()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            NSApp.activate(ignoringOtherApps: true)
            RuntimeCoordinator.shared.openMainWindow()
            Self.applyCompactWindowSizeIfNeeded()
        }
    }

    /// 旧版本会把上次的窗口尺寸（较大）自动恢复，defaultSize 不会再生效。
    /// 首次运行新版本时把窗口收缩到新的紧凑尺寸，之后仍以用户手动调整的尺寸为准。
    private static func applyCompactWindowSizeIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: "compactWindowSizeVersion") < 1 else {
            return
        }
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else {
            return
        }
        let oldFrame = window.frame
        window.setContentSize(NSSize(width: 480, height: 500))
        let newSize = window.frame.size
        window.setFrameOrigin(
            NSPoint(
                x: oldFrame.midX - newSize.width / 2,
                y: oldFrame.maxY - newSize.height
            )
        )
        defaults.set(1, forKey: "compactWindowSizeVersion")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        RuntimeCoordinator.shared.openMainWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        RuntimeCoordinator.shared.recoverAfterActivation()
        if !NSApp.windows.contains(where: \.isVisible) {
            RuntimeCoordinator.shared.openMainWindow()
        }
    }
}
