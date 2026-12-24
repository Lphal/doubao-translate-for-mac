import AppKit
import AVFoundation
import Combine
import Foundation
import DoubaoTranslateCore
import os

enum AppSheet: String, Identifiable {
    case onboarding
    case login

    var id: String { rawValue }
}

enum TranslationOrigin: Equatable {
    case input
    case selection
}

@MainActor
final class AppModel: ObservableObject {
    private struct TranslationOutputState {
        var result: TranslationResult?
        var errorMessage: String?
        var isTranslating = false
        var request: TranslationRequest?
    }

    static let shared = AppModel()

    @Published var sourceText = "" {
        didSet {
            guard sourceText != oldValue else {
                return
            }
            updateOutputState(for: .input) {
                $0.result = nil
                $0.errorMessage = nil
            }
            inputFormattedText = nil
            scheduleAutoTranslate()
        }
    }
    @Published private(set) var sourceLanguageCode: String?
    @Published private(set) var targetLanguageCode: String
    @Published private(set) var service: TranslationService
    @Published private(set) var languages = LanguageCatalog.fallbackLanguages
    @Published private(set) var authState: AuthState = .checking
    @Published private var inputOutput = TranslationOutputState()
    @Published private var selectionOutput = TranslationOutputState()
    @Published private(set) var inputFormattedText: String?
    @Published private(set) var selectionResultMaxLines: Int
    @Published private(set) var mainInputMaxLines: Int
    @Published private(set) var mainOutputMaxLines: Int
    @Published private(set) var accessibilityGranted = AccessibilityPermission.isTrusted
    @Published private(set) var shortcutOption: GlobalShortcutOption
    @Published private(set) var selectionTranslationEnabled: Bool
    @Published private(set) var richTextMode: RichTextMode
    var richTextEnabled: Bool { richTextMode != .none }
    @Published private(set) var selectionBlacklist: [BlacklistedApp]
    @Published var activeSheet: AppSheet?

    let api: TranslationAPI
    let settings: AppSettings

    private let languageClient = TranslationLanguageClient()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private static let translationTimeout: Duration = .seconds(35)
    private var translationTask: Task<Void, Never>?
    private var autoTranslateTask: Task<Void, Never>?
    private var bootstrapTask: Task<Void, Never>?
    private var didBootstrap = false
    private var lastRequest: TranslationRequest?
    private var lastOrigin: TranslationOrigin = .input

    var sourceDisplayName: String {
        guard let sourceLanguageCode else {
            return "自动检测"
        }
        return language(for: sourceLanguageCode)?.name ?? sourceLanguageCode
    }

    var targetDisplayName: String {
        language(for: targetLanguageCode)?.name ?? targetLanguageCode
    }

    func detectedSourceDisplayName(for origin: TranslationOrigin) -> String? {
        guard let code = result(for: origin)?.detectedSourceLanguageCode else {
            return nil
        }
        return language(for: code)?.name ?? code
    }

    var currentDisplayedSourceText: String {
        selectionOutput.request?.text ?? ""
    }

    func result(for origin: TranslationOrigin) -> TranslationResult? {
        outputState(for: origin).result
    }

    func errorMessage(for origin: TranslationOrigin) -> String? {
        outputState(for: origin).errorMessage
    }

    func isTranslating(for origin: TranslationOrigin) -> Bool {
        outputState(for: origin).isTranslating
    }

    var hasCompletedOnboarding: Bool {
        settings.onboardingCompleted && authState.isSignedIn && accessibilityGranted
    }

    var accountStatusLabel: String {
        switch authState {
        case .checking:
            api.hasAttemptedAuthentication ? "未登录" : "检查中"
        case .signedOut:
            "未登录"
        case let .signedIn(displayName):
            displayName ?? "已登录"
        case .expired:
            "登录已过期"
        }
    }

    init(
        api: TranslationAPI = .shared,
        settings: AppSettings = AppSettings()
    ) {
        self.api = api
        self.settings = settings
        self.service = settings.service
        self.targetLanguageCode = settings.targetLanguageCode ?? "en"
        self.selectionResultMaxLines = settings.selectionResultMaxLines
        self.mainInputMaxLines = settings.mainInputMaxLines
        self.mainOutputMaxLines = settings.mainOutputMaxLines
        self.shortcutOption = settings.shortcut
        self.selectionTranslationEnabled = settings.selectionTranslationEnabled
        self.richTextMode = settings.richTextMode
        self.selectionBlacklist = settings.selectionBlacklist
    }

    func bootstrap() {
        guard !didBootstrap else {
            return
        }
        didBootstrap = true

        refreshAccessibilityPermission()
        bootstrapTask = Task {
            await loadLanguages()
            let resolvedState = await refreshAuth()
            if !settings.onboardingCompleted {
                activeSheet = .onboarding
            } else if resolvedState == .signedOut {
                // 只有服务端明确返回未登录时才自动弹登录框；
                // 网络异常等无法确认的情况不弹窗，避免误弹后又自动关闭。
                activeSheet = .login
            }
        }
    }

    /// 等待启动时的登录检查结束（含语言列表加载）。
    func waitForBootstrap() async {
        await bootstrapTask?.value
    }

    func presentInitialFlowIfNeeded() {
        guard !settings.onboardingCompleted else {
            return
        }
        activeSheet = .onboarding
    }

    func refreshAccessibilityPermission() {
        accessibilityGranted = AccessibilityPermission.isTrusted
    }

    func requestAccessibilityPermission() {
        AccessibilityPermission.request()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            refreshAccessibilityPermission()
        }
    }

    func openAccessibilitySettings() {
        AccessibilityPermission.openSystemSettings()
    }

    func completeOnboarding() {
        settings.onboardingCompleted = true
        activeSheet = nil
    }

    func showLogin() {
        RuntimeCoordinator.shared.openMainWindow()
        activeSheet = .login
    }

    func dismissSheet() {
        activeSheet = nil
    }

    func handleLoginSucceeded(displayName: String?) {
        authState = .signedIn(displayName: displayName)
        updateOutputState(for: .input) { $0.errorMessage = nil }
        updateOutputState(for: .selection) { $0.errorMessage = nil }
        if accessibilityGranted {
            settings.onboardingCompleted = true
            activeSheet = nil
        } else {
            activeSheet = .onboarding
        }
    }

    func markAuthenticationExpired() {
        authState = .expired
    }

    func selectSourceLanguage(_ code: String?) {
        guard sourceLanguageCode != code else {
            return
        }
        sourceLanguageCode = code
        autoTranslateAfterConfigurationChange()
    }

    func selectTargetLanguage(_ code: String) {
        guard targetLanguageCode != code else {
            return
        }
        targetLanguageCode = code
        settings.targetLanguageCode = code
        autoTranslateAfterConfigurationChange()
    }

    func selectService(_ service: TranslationService) {
        guard self.service != service else {
            return
        }
        self.service = service
        settings.service = service
        autoTranslateAfterConfigurationChange()
    }

    func updateShortcut(_ shortcut: GlobalShortcutOption) {
        shortcutOption = shortcut
        settings.shortcut = shortcut
        RuntimeCoordinator.shared.reloadGlobalShortcut()
    }

    func setSelectionTranslationEnabled(_ enabled: Bool) {
        guard selectionTranslationEnabled != enabled else {
            return
        }
        selectionTranslationEnabled = enabled
        settings.selectionTranslationEnabled = enabled
        if !enabled {
            RuntimeCoordinator.shared.hideSelectionPanels()
        }
    }

    func addBlacklistedApp(bundleID: String, name: String) {
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            !id.isEmpty,
            !selectionBlacklist.contains(where: { $0.bundleID == id })
        else {
            return
        }
        selectionBlacklist.append(BlacklistedApp(bundleID: id, name: name))
        settings.selectionBlacklist = selectionBlacklist
    }

    func removeBlacklistedApp(bundleID: String) {
        let remaining = selectionBlacklist.filter { $0.bundleID != bundleID }
        guard remaining.count != selectionBlacklist.count else {
            return
        }
        selectionBlacklist = remaining
        settings.selectionBlacklist = remaining
    }

    func translateInput() {
        autoTranslateTask?.cancel()
        translate(
            text: sourceText,
            origin: .input,
            formattedText: inputFormattedText
        )
    }

    func setRichTextMode(_ mode: RichTextMode) {
        richTextMode = mode
        settings.richTextMode = mode
    }

    func updateInputFormattedText(_ formattedText: String?) {
        guard inputFormattedText != formattedText else {
            return
        }
        inputFormattedText = formattedText
    }

    func updateSelectionResultMaxLines(_ lines: Int) {
        let clamped = AppSettings.clampedTextMaxLines(lines)
        settings.selectionResultMaxLines = clamped
        selectionResultMaxLines = clamped
    }

    func updateMainInputMaxLines(_ lines: Int) {
        let clamped = AppSettings.clampedTextMaxLines(lines)
        settings.mainInputMaxLines = clamped
        mainInputMaxLines = clamped
    }

    func updateMainOutputMaxLines(_ lines: Int) {
        let clamped = AppSettings.clampedTextMaxLines(lines)
        settings.mainOutputMaxLines = clamped
        mainOutputMaxLines = clamped
    }

    func translateSelection(_ text: String, formattedText: String? = nil) {
        autoTranslateTask?.cancel()
        translate(text: text, origin: .selection, formattedText: formattedText)
    }

    func prepareSelectionTranslation(_ text: String) {
        cancelTranslation()
        selectionOutput = TranslationOutputState(
            result: nil, errorMessage: nil, isTranslating: true,
            request: TranslationRequest(text: text, sourceLanguageCode: sourceLanguageCode,
                                        targetLanguageCode: targetLanguageCode, service: service)
        )
        lastOrigin = .selection
    }

    func cancelSelectionPreparation() {
        selectionOutput.isTranslating = false
    }

    func retranslate(origin: TranslationOrigin) {
        autoTranslateTask?.cancel()
        guard let request = outputState(for: origin).request else {
            if origin == .input {
                translateInput()
            }
            return
        }
        translate(
            text: request.text,
            origin: origin,
            formattedText: request.normalizedFormattedText
        )
    }

    func cancelTranslation() {
        autoTranslateTask?.cancel()
        autoTranslateTask = nil
        translationTask?.cancel()
        translationTask = nil
        updateOutputState(for: lastOrigin) { $0.isTranslating = false }
    }

    func copyResult(for origin: TranslationOrigin) {
        guard let result = result(for: origin) else {
            return
        }
        let plainText = result.isFormatted
            ? MarkdownTextRenderer.plainText(from: result.translatedText)
            : result.translatedText
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        if result.isFormatted,
           let attributed = MarkdownTextRenderer.attributedString(
               from: result.translatedText,
               fontSize: 13
           ),
           let rtf = try? attributed.data(
               from: NSRange(location: 0, length: attributed.length),
               documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
           ) {
            pasteboard.declareTypes([.rtf, .string], owner: nil)
            pasteboard.setData(rtf, forType: .rtf)
            pasteboard.setString(plainText, forType: .string)
        } else {
            pasteboard.setString(plainText, forType: .string)
        }
    }

    func speakResult(for origin: TranslationOrigin) {
        guard let result = result(for: origin) else {
            return
        }
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
            return
        }
        let spokenText = result.isFormatted
            ? MarkdownTextRenderer.plainText(from: result.translatedText)
            : result.translatedText
        let utterance = AVSpeechUtterance(string: spokenText)
        utterance.voice = AVSpeechSynthesisVoice(language: result.targetLanguageCode)
        speechSynthesizer.speak(utterance)
    }

    func logout() async {
        await api.logout()
        authState = .signedOut
    }

    func language(for code: String) -> Language? {
        languages.first(where: { $0.code == code })
    }

    private func loadLanguages() async {
        do {
            let remoteLanguages = try await languageClient.fetchLanguages()
            guard !remoteLanguages.isEmpty else {
                return
            }
            languages = remoteLanguages
            if !remoteLanguages.contains(where: { $0.code == targetLanguageCode }) {
                targetLanguageCode = TargetLanguagePolicy.defaultTargetCode(
                    for: sourceText,
                    availableLanguages: remoteLanguages
                )
            }
        } catch {
            languages = LanguageCatalog.fallbackLanguages
        }
    }

    /// 启动时检查登录状态。返回服务端明确给出的状态；
    /// 若始终因网络等原因失败则返回 nil（此时不应自动弹登录框）。
    @discardableResult
    private func refreshAuth() async -> AuthState? {
        var resolvedState: AuthState?
        for attempt in 0..<3 {
            if attempt > 0 {
                try? await Task.sleep(for: .milliseconds(600))
            }
            do {
                let state = try await api.authStatus()
                if state.isSignedIn {
                    authState = state
                    return state
                }
                // Cookie 可能尚未就绪导致误判未登录，稍后重试确认。
                resolvedState = state
            } catch {
                continue
            }
        }
        authState = resolvedState ?? .signedOut
        return resolvedState
    }

    /// 根据文本与源语言修正目标语言：
    /// - 首次使用时按文本推断默认目标；
    /// - 目标语言与源语言相同时（如中文输入、目标仍是中文）自动切换翻译方向。
    private func resolveTargetLanguage(for text: String) {
        let effectiveSource = sourceLanguageCode ?? TargetLanguagePolicy.inferredSourceCode(for: text)
        guard settings.targetLanguageCode == nil || targetLanguageCode == effectiveSource else {
            return
        }
        let newTarget = TargetLanguagePolicy.defaultTargetCode(
            for: text,
            availableLanguages: languages
        )
        guard newTarget != targetLanguageCode else {
            return
        }
        targetLanguageCode = newTarget
        settings.targetLanguageCode = newTarget
    }

    private func translate(
        text: String,
        origin: TranslationOrigin,
        formattedText: String?,
        showsLoginPrompt: Bool = true
    ) {
        updateOutputState(for: origin) { $0.errorMessage = nil }
        resolveTargetLanguage(for: text)

        let request = TranslationRequest(
            text: text,
            sourceLanguageCode: sourceLanguageCode,
            targetLanguageCode: targetLanguageCode,
            service: service,
            formattedText: richTextEnabled ? formattedText : nil,
            richTextMode: richTextMode
        )

        do {
            try request.validate()
        } catch {
            updateOutputState(for: origin) {
                $0.errorMessage = error.localizedDescription
                $0.isTranslating = false
                $0.result = nil
            }
            return
        }

        if authState == .checking, let bootstrapTask {
            // 启动时的登录检查尚未完成：等检查结束再决定，
            // 避免检查期间误弹登录框、检查通过后又立刻关闭。
            translationTask?.cancel()
            updateOutputState(for: origin) {
                $0.isTranslating = true
                $0.result = nil
                $0.request = request
            }
            lastOrigin = origin
            lastRequest = request
            translationTask = Task { [weak self] in
                await bootstrapTask.value
                guard let self, !Task.isCancelled else {
                    return
                }
                self.translate(
                    text: text,
                    origin: origin,
                    formattedText: formattedText,
                    showsLoginPrompt: showsLoginPrompt
                )
            }
            return
        }

        guard authState.isSignedIn else {
            if showsLoginPrompt {
                activeSheet = .login
            }
            updateOutputState(for: origin) {
                $0.errorMessage = TranslationAPIError.notAuthenticated.localizedDescription
                $0.isTranslating = false
            }
            return
        }

        if outputState(for: lastOrigin).isTranslating {
            updateOutputState(for: lastOrigin) { $0.isTranslating = false }
        }
        translationTask?.cancel()
        updateOutputState(for: origin) {
            $0.isTranslating = true
            $0.result = nil
            $0.errorMessage = nil
            $0.request = request
        }
        lastOrigin = origin
        lastRequest = request
        settings.targetLanguageCode = targetLanguageCode

        translationTask = Task {
            let started = ContinuousClock.now
            do {
                let translated = try await translateWithTimeout(request)
                try Task.checkCancellation()
                if origin == .selection {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "DoubaoTranslate", category: "Selection")
                        .info("翻译请求耗时 \(String(describing: started.duration(to: .now)), privacy: .public)")
                }
                updateOutputState(for: origin) {
                    $0.result = translated
                    $0.isTranslating = false
                    $0.errorMessage = nil
                }
            } catch is CancellationError {
                // 已被新的翻译请求取代，状态由新任务管理。
            } catch let error as TranslationAPIError {
                guard !Task.isCancelled else {
                    return
                }
                if error == .timedOut {
                    api.resetConnection()
                }
                if error == .authenticationExpired {
                    authState = .expired
                    activeSheet = .login
                }
                updateOutputState(for: origin) {
                    $0.errorMessage = error.localizedDescription
                    $0.isTranslating = false
                }
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                updateOutputState(for: origin) {
                    $0.errorMessage = error.localizedDescription
                    $0.isTranslating = false
                }
            }
        }
    }

    /// URLSession 的流式响应偶尔会保持连接但不结束；给整个翻译流程再加一道硬超时。
    private func translateWithTimeout(
        _ request: TranslationRequest
    ) async throws -> TranslationResult {
        let api = self.api
        return try await withThrowingTaskGroup(of: TranslationResult.self) { group in
            group.addTask {
                try await api.translate(request)
            }
            group.addTask {
                try await Task.sleep(for: Self.translationTimeout)
                throw TranslationAPIError.timedOut
            }

            defer {
                group.cancelAll()
            }
            guard let result = try await group.next() else {
                throw TranslationAPIError.timedOut
            }
            return result
        }
    }

    private func outputState(for origin: TranslationOrigin) -> TranslationOutputState {
        switch origin {
        case .input:
            inputOutput
        case .selection:
            selectionOutput
        }
    }

    private func updateOutputState(
        for origin: TranslationOrigin,
        _ update: (inout TranslationOutputState) -> Void
    ) {
        var state = outputState(for: origin)
        update(&state)
        switch origin {
        case .input:
            inputOutput = state
        case .selection:
            selectionOutput = state
        }
    }

    /// 输入停止一小段时间后自动翻译；继续输入会重新计时。
    private func scheduleAutoTranslate() {
        autoTranslateTask?.cancel()
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            cancelTranslation()
            return
        }
        guard sourceText.count <= TranslationRequest.maximumTextLength else {
            return
        }
        autoTranslateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, !Task.isCancelled else {
                return
            }
            if self.authState == .checking {
                await self.bootstrapTask?.value
                guard !Task.isCancelled else {
                    return
                }
            }
            // 自动翻译不主动弹登录框，未登录时由界面横幅提示。
            guard self.authState.isSignedIn else {
                return
            }
            guard self.sourceText.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else {
                return
            }
            self.translate(
                text: self.sourceText,
                origin: .input,
                formattedText: self.inputFormattedText,
                showsLoginPrompt: false
            )
        }
    }

    /// 切换语言 / 翻译服务后立即重新翻译当前内容。
    private func autoTranslateAfterConfigurationChange() {
        autoTranslateTask?.cancel()
        // 划词翻译上下文中应继续翻译划词内容，而不是主窗口输入框的
        // sourceText（那可能是更早的历史输入，会把面板的“原文”覆盖掉）。
        if lastOrigin == .selection, let lastRequest {
            translate(
                text: lastRequest.text,
                origin: .selection,
                formattedText: lastRequest.normalizedFormattedText,
                showsLoginPrompt: false
            )
        } else if !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            translate(
                text: sourceText,
                origin: .input,
                formattedText: inputFormattedText,
                showsLoginPrompt: false
            )
        } else if let lastRequest {
            translate(
                text: lastRequest.text,
                origin: lastOrigin,
                formattedText: lastRequest.normalizedFormattedText,
                showsLoginPrompt: false
            )
        }
    }
}
