import SwiftUI
import WebKit
import DoubaoTranslateCore

@MainActor
struct LoginSheetView: View {
    @EnvironmentObject private var model: AppModel
    @State private var loginError: String?
    @State private var reloadToken = UUID()

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("登录豆包")
                        .font(.system(size: 20, weight: .bold))
                    Text("登录成功后窗口会自动关闭")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if model.settings.onboardingCompleted {
                        model.dismissSheet()
                    } else {
                        model.activeSheet = .onboarding
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .background(Color.primary.opacity(0.055))
                .clipShape(Circle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            ZStack {
                DoubaoLoginWebView { message in
                    loginError = message
                }
                .id(reloadToken)

                if let loginError {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text(loginError)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Button("重新加载") {
                            self.loginError = nil
                            reloadToken = UUID()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(24)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .frame(width: 820, height: 660)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            await pollLoginState()
        }
    }

    private func pollLoginState() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else {
                return
            }
            do {
                let state = try await model.api.authStatus()
                if case let .signedIn(name) = state {
                    model.handleLoginSucceeded(displayName: name)
                    return
                }
            } catch {
                continue
            }
        }
    }
}

struct DoubaoLoginWebView: NSViewRepresentable {
    let onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFailure: onFailure)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: TranslationAPI.loginURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onFailure: (String) -> Void

        init(onFailure: @escaping (String) -> Void) {
            self.onFailure = onFailure
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onFailure("登录页加载失败，请检查网络后重试")
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            onFailure("登录页加载失败，请检查网络后重试")
        }
    }
}
