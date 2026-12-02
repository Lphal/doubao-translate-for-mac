import SwiftUI
import DoubaoTranslateCore

@MainActor
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text("开始使用豆包翻译")
                    .font(.system(size: 24, weight: .bold))
                Text("完成下面两项设置，即可跨应用划词翻译。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            OnboardingStep(
                number: 1,
                title: "辅助功能权限",
                description: "用于读取当前选中的文字，不读取其他输入内容。",
                isComplete: model.accessibilityGranted,
                primaryTitle: model.accessibilityGranted ? "已授权" : "授权",
                action: {
                    model.requestAccessibilityPermission()
                }
            )

            OnboardingStep(
                number: 2,
                title: "登录豆包账号",
                description: "使用已有豆包账号和额度，登录信息只保存在本应用。",
                isComplete: model.authState.isSignedIn,
                primaryTitle: model.authState.isSignedIn ? "已登录" : "登录",
                action: {
                    model.showLogin()
                }
            )

            Spacer()

            HStack {
                Button("稍后设置") {
                    model.dismissSheet()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)

                Spacer()

                Button("开始使用") {
                    model.completeOnboarding()
                }
                .buttonStyle(.borderedProminent)
                .tint(UITheme.accent)
                .disabled(!model.accessibilityGranted || !model.authState.isSignedIn)
            }
        }
        .padding(28)
        .frame(width: 540, height: 410)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.refreshAccessibilityPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccessibilityPermission()
        }
    }
}

private struct OnboardingStep: View {
    let number: Int
    let title: String
    let description: String
    let isComplete: Bool
    let primaryTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle()
                    .fill(isComplete ? Color.green.opacity(0.14) : UITheme.accent.opacity(0.12))
                if isComplete {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.green)
                } else {
                    Text("\(number)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(UITheme.accent)
                }
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(primaryTitle, action: action)
                .buttonStyle(.bordered)
                .disabled(isComplete)
        }
        .padding(16)
        .surface()
    }
}
