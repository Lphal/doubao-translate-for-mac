import AppKit
import SwiftUI

@MainActor
struct MenuContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openMainWindow()
        } label: {
            Label("打开翻译窗口", systemImage: "macwindow")
        }

        Divider()

        Button {
            RuntimeCoordinator.shared.translateCurrentSelection()
        } label: {
            Label("翻译当前选区", systemImage: "selection.pin.in.out")
        }

        Button {
            RuntimeCoordinator.shared.translateClipboard()
        } label: {
            Label("翻译剪贴板", systemImage: "doc.on.clipboard")
        }

        Divider()

        Button {
            openMainWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                model.showLogin()
            }
        } label: {
            Label(model.authState.isSignedIn ? "豆包账号" : "登录豆包…", systemImage: "person.crop.circle")
        }

        SettingsLink {
            Label("设置…", systemImage: "gearshape")
        }

        Divider()

        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label("退出豆包翻译", systemImage: "power")
        }
        .keyboardShortcut("q")
    }

    private func openMainWindow() {
        openWindow(id: "main")
        RuntimeCoordinator.shared.openMainWindow()
    }
}
