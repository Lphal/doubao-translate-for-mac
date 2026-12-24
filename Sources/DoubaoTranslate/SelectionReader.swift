import AppKit
import os
import ApplicationServices
import Carbon

struct SelectionCapture: Equatable {
    let text: String
    let anchor: NSRect
    var formattedText: String? = nil
}

enum SelectionReader {
    private static let accessibilityMessagingTimeout: Float = 0.75
    static let simulatedCopyEventTag: Int64 = 0x4442544C434F5059

    @MainActor private static var isCopyFallbackActive = false

    static func capture(
        preferredAnchor: NSPoint? = nil,
        includeFormatting: Bool = false
    ) -> SelectionCapture? {
        guard AccessibilityPermission.isTrusted, !IsSecureEventInputEnabled() else {
            return nil
        }
        guard
            let application = NSWorkspace.shared.frontmostApplication,
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            return nil
        }

        let applicationElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(
            applicationElement,
            accessibilityMessagingTimeout
        )
        guard
            let focusedElement = copyAttribute(applicationElement, kAXFocusedUIElementAttribute)
        else {
            return nil
        }

        let element = focusedElement as! AXUIElement
        guard !isSecureField(element) else {
            return nil
        }
        guard
            let rawText = copyAttribute(element, kAXSelectedTextAttribute) as? String
        else {
            return nil
        }

        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 10_000 else {
            return nil
        }

        let formattedText = includeFormatting
            ? selectedRangeValue(for: element)
                .flatMap { attributedSelection(for: element, range: $0) }
                .flatMap {
                    SelectionRichText.markdown(from: $0, matching: text)
                }
            : nil
        let anchor = preferredAnchor.map { NSRect(origin: $0, size: .zero) } ??
            selectionBounds(for: element).map(convertAXRectToAppKit) ?? mouseAnchor(preferredAnchor: nil)
        return SelectionCapture(
            text: text,
            anchor: anchor,
            formattedText: formattedText
        )
    }

    /// 带兜底的划词读取：先走辅助功能接口；浏览器 / Electron 编辑器拿不到选中文本时，
    /// 先尝试唤醒其辅助功能树；仍失败且本次是拖选 / 双击手势时，模拟 ⌘C 从剪贴板
    /// 读取（读取后恢复剪贴板）。
    @MainActor
    static func captureWithFallback(
        preferredAnchor: NSPoint? = nil,
        allowCopyFallback: Bool = true,
        includeFormatting: Bool = false
    ) async -> SelectionCapture? {
        if let capture = capture(preferredAnchor: preferredAnchor) {
            return capture
        }
        guard
            AccessibilityPermission.isTrusted,
            !IsSecureEventInputEnabled(),
            let application = NSWorkspace.shared.frontmostApplication,
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            let bundleID = application.bundleIdentifier,
            fallbackBundleIDs.contains(bundleID)
        else {
            return nil
        }

        // Chromium 系浏览器（Edge 等）与 Electron 应用（VS Code）不会主动构建辅助功能树，
        // Firefox 的网页内容无障碍默认也关闭；显式请求启用后重试。
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(
            appElement,
            accessibilityMessagingTimeout
        )
        AXUIElementSetAttributeValue(
            appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue
        )
        AXUIElementSetAttributeValue(
            appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue
        )
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else {
            return nil
        }
        if let capture = capture(preferredAnchor: preferredAnchor) {
            return capture
        }

        guard allowCopyFallback else {
            return nil
        }
        return await captureViaCopyCommand(preferredAnchor: preferredAnchor, includeFormatting: includeFormatting)
    }

    /// 浮泡出现后、真正发起翻译前再补一次富文本读取。
    /// 浏览器通常可通过辅助功能返回带样式的选区；仍拿不到时，
    /// 对支持的应用使用会恢复剪贴板的 ⌘C 兜底。
    @MainActor
    static func enrichFormatting(_ capture: SelectionCapture) async -> SelectionCapture {
        if capture.formattedText != nil {
            return capture
        }

        if let refreshed = SelectionReader.capture(
            preferredAnchor: capture.anchor.origin,
            includeFormatting: true
        ),
           SelectionRichText.matchesSelection(refreshed.text, capture.text),
           refreshed.formattedText != nil {
            return SelectionCapture(
                text: capture.text,
                anchor: capture.anchor,
                formattedText: refreshed.formattedText
            )
        }

        guard
            let application = NSWorkspace.shared.frontmostApplication,
            let bundleID = application.bundleIdentifier,
            fallbackBundleIDs.contains(bundleID)
        else {
            return capture
        }

        guard let copied = await captureViaCopyCommand(preferredAnchor: capture.anchor.origin),
              SelectionRichText.matchesSelection(copied.text, capture.text)
        else {
            return capture
        }
        return SelectionCapture(
            text: capture.text,
            anchor: capture.anchor,
            formattedText: copied.formattedText
        )
    }

    /// 需要兜底的应用（其余应用避免动用户剪贴板）。
    private static let fallbackBundleIDs: Set<String> = [
        // Chromium 系浏览器
        "com.microsoft.edgemac",
        "com.microsoft.edgemac.Beta",
        "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary",
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.dev",
        "com.google.Chrome.canary",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        // Firefox
        "org.mozilla.firefox",
        "org.mozilla.firefoxbeta",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
        // Electron 编辑器
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
    ]

    /// 兜底：模拟 ⌘C，从剪贴板读取选中文本；无论成功与否都尽量恢复原剪贴板内容。
    @MainActor
    private static func captureViaCopyCommand(preferredAnchor: NSPoint?, includeFormatting: Bool = true) async -> SelectionCapture? {
        guard !isCopyFallbackActive else {
            return nil
        }
        guard
            let application = NSWorkspace.shared.frontmostApplication,
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            let bundleID = application.bundleIdentifier,
            fallbackBundleIDs.contains(bundleID)
        else {
            return nil
        }

        isCopyFallbackActive = true
        defer {
            isCopyFallbackActive = false
        }

        let pasteboard = NSPasteboard.general
        let savedPasteboard = PasteboardSnapshot(pasteboard)
        let previousChangeCount = pasteboard.changeCount

        guard
            let source = CGEventSource(stateID: .combinedSessionState),
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        else {
            return nil
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.setIntegerValueField(.eventSourceUserData, value: simulatedCopyEventTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: simulatedCopyEventTag)
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        var copiedText: String?
        var copiedAttributedText: NSAttributedString?
        var copiedChangeCount: Int?
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(25))
            guard !Task.isCancelled else {
                break
            }
            if pasteboard.changeCount != previousChangeCount {
                copiedChangeCount = pasteboard.changeCount
                copiedText = pasteboard.string(forType: .string)
                if includeFormatting {
                    copiedAttributedText = SelectionRichText.attributedString(from: pasteboard)
                }
                break
            }
        }

        // 只在剪贴板仍然是我们刚写入的复制结果时恢复，避免覆盖用户期间的新复制。
        if let copiedChangeCount,
           pasteboard.changeCount == copiedChangeCount {
            savedPasteboard?.restore(to: pasteboard)
        }

        guard let copiedText else {
            return nil
        }
        let text = copiedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 10_000 else {
            return nil
        }
        let formattedText = copiedAttributedText.flatMap {
            SelectionRichText.markdown(from: $0, matching: text)
        }
        return SelectionCapture(
            text: text,
            anchor: mouseAnchor(preferredAnchor: preferredAnchor),
            formattedText: formattedText
        )
    }

    static func clipboardCapture(includeFormatting: Bool = true) -> SelectionCapture? {
        guard let value = NSPasteboard.general.string(forType: .string) else {
            return nil
        }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 10_000 else {
            return nil
        }
        let formattedText = includeFormatting ? SelectionRichText.attributedString(from: .general).flatMap {
            SelectionRichText.markdown(from: $0, matching: text)
        } : nil
        let anchor = NSRect(origin: NSEvent.mouseLocation, size: .zero)
        return SelectionCapture(
            text: text,
            anchor: anchor,
            formattedText: formattedText
        )
    }

    private static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private static func isSecureField(_ element: AXUIElement) -> Bool {
        let role = copyAttribute(element, kAXRoleAttribute) as? String
        let subrole = copyAttribute(element, kAXSubroleAttribute) as? String
        return role == "AXSecureTextField" || subrole == "AXSecureTextField"
    }

    private static func selectionBounds(for element: AXUIElement) -> CGRect? {
        guard let rangeValue = selectedRangeValue(for: element) else {
            return nil
        }

        var boundsValue: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                rangeValue,
                &boundsValue
            ) == .success,
            let boundsValue,
            CFGetTypeID(boundsValue) == AXValueGetTypeID()
        else {
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(boundsValue as! AXValue, .cgRect, &rect), !rect.isEmpty else {
            return nil
        }
        return rect
    }

    private static func convertAXRectToAppKit(_ rect: CGRect) -> NSRect {
        let referenceHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(
            x: rect.minX,
            y: referenceHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private static func mouseAnchor(preferredAnchor: NSPoint?) -> NSRect {
        let point = preferredAnchor ?? NSEvent.mouseLocation
        return NSRect(x: point.x, y: point.y, width: 1, height: 1)
    }

    private static func selectedRangeValue(for element: AXUIElement) -> AXValue? {
        guard
            let rangeValue = copyAttribute(element, kAXSelectedTextRangeAttribute),
            CFGetTypeID(rangeValue) == AXValueGetTypeID()
        else {
            return nil
        }

        var range = CFRange()
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) else {
            return nil
        }
        return AXValueCreate(.cfRange, &range)
    }

    private static func attributedSelection(
        for element: AXUIElement,
        range: AXValue
    ) -> NSAttributedString? {
        if let value = parameterizedAttributeValue(
            for: element,
            attribute: kAXRTFForRangeParameterizedAttribute,
            range: range
        ) {
            if let data = value as? Data,
               let attributed = SelectionRichText.attributedString(fromRTF: data) {
                return attributed
            }
            if let string = value as? String,
               let attributed = SelectionRichText.attributedString(
                   fromRTF: Data(string.utf8)
               ) {
                return attributed
            }
        }

        if let value = parameterizedAttributeValue(
            for: element,
            attribute: kAXAttributedStringForRangeParameterizedAttribute,
            range: range
        ) {
            return value as? NSAttributedString
        }
        return nil
    }

    private static func parameterizedAttributeValue(
        for element: AXUIElement,
        attribute: String,
        range: AXValue
    ) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            attribute as CFString,
            range,
            &value
        ) == .success else {
            return nil
        }
        return value
    }

}

/// `NSPasteboardItem` 不能从原 pasteboard 取下后再次写入同一个 pasteboard，
/// 否则 AppKit 会抛出“already associated with another pasteboard”异常。
/// 在模拟复制前把每个 item 的数据复制成快照，再基于快照恢复。
private struct PasteboardSnapshot {
    private struct Item {
        let dataByType: [NSPasteboard.PasteboardType: Data]
    }

    private let items: [Item]

    init?(_ pasteboard: NSPasteboard) {
        guard let pasteboardItems = pasteboard.pasteboardItems,
              !pasteboardItems.isEmpty
        else {
            return nil
        }

        let snapshots = pasteboardItems.compactMap { item -> Item? in
            var dataByType: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dataByType[type] = data
                }
            }
            return dataByType.isEmpty ? nil : Item(dataByType: dataByType)
        }
        guard !snapshots.isEmpty else {
            return nil
        }
        items = snapshots
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restoredItems = items.map { snapshot in
            let item = NSPasteboardItem()
            for (type, data) in snapshot.dataByType {
                item.setData(data, forType: type)
            }
            return item
        }
        if !pasteboard.writeObjects(restoredItems) {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "DoubaoTranslate", category: "Selection")
                .error("恢复剪贴板失败")
        }
    }
}
