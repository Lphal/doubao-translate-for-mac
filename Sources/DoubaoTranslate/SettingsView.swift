import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DoubaoTranslateCore

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("权限") {
                LabeledContent("辅助功能") {
                    HStack(spacing: 10) {
                        Text(model.accessibilityGranted ? "已授权" : "未授权")
                            .foregroundStyle(model.accessibilityGranted ? .green : .secondary)
                        Button(model.accessibilityGranted ? "打开系统设置" : "授权") {
                            if model.accessibilityGranted {
                                model.openAccessibilitySettings()
                            } else {
                                model.requestAccessibilityPermission()
                            }
                        }
                    }
                }
            }

            Section("划词") {
                Toggle("启用划词翻译", isOn: Binding(
                    get: { model.selectionTranslationEnabled },
                    set: { model.setSelectionTranslationEnabled($0) }
                ))
                Text("关闭后选中文字不再自动弹出翻译图标；快捷键与菜单翻译仍可使用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("全局快捷键", selection: Binding(
                    get: { model.shortcutOption },
                    set: { model.updateShortcut($0) }
                )) {
                    ForEach(GlobalShortcutOption.allCases, id: \.self) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                Text("无法读取选区时，可按快捷键重新尝试；也可从菜单栏翻译剪贴板。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("文本高度") {
                TextHeightLimitRow(
                    title: "划词译文框",
                    lines: Binding(
                        get: { model.selectionResultMaxLines },
                        set: { model.updateSelectionResultMaxLines($0) }
                    )
                )
                TextHeightLimitRow(
                    title: "主窗口原文框",
                    lines: Binding(
                        get: { model.mainInputMaxLines },
                        set: { model.updateMainInputMaxLines($0) }
                    )
                )
                TextHeightLimitRow(
                    title: "主窗口译文框",
                    lines: Binding(
                        get: { model.mainOutputMaxLines },
                        set: { model.updateMainOutputMaxLines($0) }
                    )
                )
                Text("默认 5 行；超过设定行数后，内容在框内滚动。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("划词黑名单") {
                if model.selectionBlacklist.isEmpty {
                    Text("黑名单为空。加入黑名单的应用中，选中文字不会自动弹出翻译图标。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.selectionBlacklist) { app in
                        BlacklistRow(app: app) {
                            model.removeBlacklistedApp(bundleID: app.bundleID)
                        }
                    }
                }
                Button {
                    presentBlacklistAppPicker()
                } label: {
                    Label("添加应用…", systemImage: "plus")
                }
            }

            Section("账号") {
                LabeledContent("豆包账号") {
                    HStack {
                        Text(accountLabel)
                            .foregroundStyle(.secondary)
                        Button(model.authState.isSignedIn ? "退出登录" : "登录") {
                            if model.authState.isSignedIn {
                                Task {
                                    await model.logout()
                                }
                            } else {
                                model.showLogin()
                            }
                        }
                    }
                }
            }

            Section("翻译") {
                Picker("保留富文本格式", selection: Binding(
                    get: { model.richTextMode },
                    set: { model.setRichTextMode($0) }
                )) {
                    ForEach(RichTextMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Text("简单保留将格式化文本整体翻译；增强保留会拆分处理标题和链接。保留格式时，划词可能需要临时使用剪贴板。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("当前服务", value: model.service.displayName)
                LabeledContent("目标语言", value: model.targetDisplayName)
            }

            Section("关于") {
                if let appVersion {
                    LabeledContent("版本", value: appVersion)
                }
                Text("豆包翻译是非官方客户端，仅用于个人本机翻译。选中文字后才会发送到豆包服务，应用不保存原文或译文历史。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(12)
        .frame(width: 520, height: 640)
        .onAppear {
            model.refreshAccessibilityPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccessibilityPermission()
        }
    }

    private var accountLabel: String {
        model.accountStatusLabel
    }

    private var appVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    private func presentBlacklistAppPicker() {
        let panel = NSOpenPanel()
        panel.title = "选择要加入黑名单的应用"
        panel.prompt = "加入黑名单"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        let bundle = Bundle(url: url)
        let fallbackName = url.deletingPathExtension().lastPathComponent
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? fallbackName
        model.addBlacklistedApp(
            bundleID: bundle?.bundleIdentifier ?? fallbackName,
            name: name
        )
    }
}

private struct TextHeightLimitRow: View {
    let title: String
    @Binding var lines: Int

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text("\(lines) 行")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Stepper(
                    "",
                    value: $lines,
                    in: AppSettings.textMaxLinesRange
                )
                .labelsHidden()
            }
        }
    }
}

/// 黑名单行：应用图标 + 名称 + Bundle ID，右侧移除按钮。
private struct BlacklistRow: View {
    let app: BlacklistedApp
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .lineLimit(1)
                Text(app.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button(action: remove) {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("从黑名单移除")
        }
    }

    private var appIcon: NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}
