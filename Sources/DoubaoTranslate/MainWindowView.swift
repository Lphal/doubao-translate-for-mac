import SwiftUI
import DoubaoTranslateCore

@MainActor
struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel
    @State private var sourceFocused = false
    @AppStorage("pinMainWindowOnTop") private var pinOnTop = false
    @State private var hostingWindow: NSWindow?

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 10)

            Divider()
                .opacity(0.65)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PermissionBannerIfNeeded()
                    languageBar
                    inputSection
                    resultSection
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
        }
        .background(UITheme.windowBackground)
        .sheet(item: $model.activeSheet) { sheet in
            switch sheet {
            case .onboarding:
                OnboardingView()
                    .environmentObject(model)
            case .login:
                LoginSheetView()
                    .environmentObject(model)
            }
        }
        .onAppear {
            model.refreshAccessibilityPermission()
            sourceFocused = true
            model.presentInitialFlowIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccessibilityPermission()
        }
        .background(WindowAccessor { window in
            guard let window else {
                return
            }
            if hostingWindow !== window {
                hostingWindow = window
            }
            window.level = pinOnTop ? .floating : .normal
        })
        .onChange(of: pinOnTop) { _, pinned in
            hostingWindow?.level = pinned ? .floating : .normal
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("翻译")
                .font(.system(size: 22, weight: .bold))
            Spacer()
            ProviderMenu(model: model)
            Button {
                pinOnTop.toggle()
            } label: {
                Image(systemName: pinOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 13, weight: .medium))
                    .rotationEffect(.degrees(45))
                    .headerIconHover(size: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(pinOnTop ? AnyShapeStyle(UITheme.accent) : AnyShapeStyle(.secondary))
            .help(pinOnTop ? "取消置顶" : "置顶窗口")
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .headerIconHover(size: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("设置")
        }
    }

    private var languageBar: some View {
        LanguageSelectionBar(model: model)
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("原文")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(model.sourceText.count)/\(TranslationRequest.maximumTextLength)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(
                        model.sourceText.count > TranslationRequest.maximumTextLength
                            ? AnyShapeStyle(Color.red)
                            : AnyShapeStyle(.secondary)
                    )
            }

            ZStack(alignment: .topLeading) {
                if model.sourceText.isEmpty {
                    Text("输入或粘贴要翻译的文字")
                        .font(.system(size: TranslationTextLayout.inputFontSize))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 1)
                        .allowsHitTesting(false)
                }

                AutoHeightTextEditor(
                    text: $model.sourceText,
                    formattedText: Binding(
                        get: { model.inputFormattedText },
                        set: { model.updateInputFormattedText($0) }
                    ),
                    isFocused: $sourceFocused,
                    fontSize: TranslationTextLayout.inputFontSize,
                    maxVisibleHeight: TranslationTextLayout.inputMaxVisibleHeight(
                        lines: model.mainInputMaxLines
                    )
                )
                .frame(maxWidth: .infinity, minHeight: 38)
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: UITheme.panelRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: UITheme.panelRadius, style: .continuous)
                    .strokeBorder(UITheme.border)
            }

            HStack {
                Button {
                    model.sourceText = ""
                    sourceFocused = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                        Text("清空")
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(model.sourceText.isEmpty)

                Spacer()

                Button {
                    model.translateInput()
                } label: {
                    HStack(spacing: 6) {
                        Text("翻译")
                        Image(systemName: "arrow.down")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                }
                .buttonStyle(.borderedProminent)
                .tint(UITheme.accent)
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(model.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("译文")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(model.targetDisplayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            TranslationResultContent(
                model: model,
                resultTextMaxVisibleHeight: TranslationTextLayout.resultMaxVisibleHeight(
                    lines: model.mainOutputMaxLines
                )
            )
                .padding(12)
                .frame(
                    maxWidth: .infinity,
                    minHeight: 38,
                    alignment: .topLeading
                )
                .surface()
        }
    }
}

private struct PermissionBannerIfNeeded: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if !model.accessibilityGranted || !model.authState.isSignedIn {
            HStack(spacing: 10) {
                Image(systemName: !model.accessibilityGranted ? "accessibility" : "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(UITheme.accent)

                VStack(alignment: .leading, spacing: 1) {
                    Text(!model.accessibilityGranted ? "需要辅助功能权限" : "需要登录豆包账号")
                        .font(.system(size: 12, weight: .semibold))
                    Text(
                        !model.accessibilityGranted
                            ? "授权后才能检测其他应用中的文字选区。"
                            : "登录信息仅保存在本应用自己的 WebKit 数据中。"
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if !model.accessibilityGranted {
                    Button("去授权") {
                        model.requestAccessibilityPermission()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("登录") {
                        model.showLogin()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(12)
            .background(UITheme.accentSoft.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: UITheme.panelRadius, style: .continuous))
        }
    }
}
