import AppKit
import SwiftUI
import DoubaoTranslateCore

struct TranslationResultContent: View {
    @ObservedObject var model: AppModel
    /// 译文最大可见高度；超过后出现滚动条。nil 表示不限制（铺满外框）。
    var resultTextMaxVisibleHeight: CGFloat? = nil
    @State private var copied = false

    var body: some View {
        Group {
            if model.isTranslating {
                loadingState
            } else if let result = model.result {
                successState(result)
            } else if model.errorMessage != nil {
                errorState
            } else {
                emptyState
            }
        }
    }

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在翻译…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 76)
    }

    private func successState(_ result: TranslationResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SelectableText(
                text: result.translatedText,
                fontSize: 15,
                maxVisibleHeight: resultTextMaxVisibleHeight
            )
            .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 160, alignment: .leading)

            if let detectedSource = model.detectedSourceDisplayName {
                Text("检测到 \(detectedSource)")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 6) {
                IconActionButton(systemImage: copied ? "checkmark" : "doc.on.doc", help: "复制译文") {
                    model.copyResult()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                }
                IconActionButton(systemImage: "speaker.wave.2", help: "朗读译文") {
                    model.speakResult()
                }
                IconActionButton(systemImage: "arrow.clockwise", help: "重新翻译") {
                    model.retranslate()
                }
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }

    private var errorState: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = model.errorMessage {
                ErrorBanner(
                    message: message,
                    retry: model.authState.isSignedIn ? { model.retranslate() } : nil
                )
            }
            if !model.authState.isSignedIn {
                Button("登录豆包") {
                    model.showLogin()
                }
                .buttonStyle(.borderedProminent)
                .tint(UITheme.accent)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: "text.quote")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.tertiary)
            Text("输入后自动翻译，或选中任意应用中的文字")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 76)
    }
}

