import AppKit
import ApplicationServices
import Carbon

struct SelectionCapture: Equatable {
    let text: String
    let anchor: NSRect
}

enum SelectionReader {
    static func capture(preferredAnchor: NSPoint? = nil) -> SelectionCapture? {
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

        let anchor = selectionBounds(for: element).map(convertAXRectToAppKit) ??
            mouseAnchor(preferredAnchor: preferredAnchor)
        return SelectionCapture(text: text, anchor: anchor)
    }

    /// 带兜底的划词读取：先走辅助功能接口；浏览器 / Electron 编辑器拿不到选中文本时，
    /// 先尝试唤醒其辅助功能树；仍失败且本次是拖选 / 双击手势时，模拟 ⌘C 从剪贴板
    /// 读取（读取后恢复剪贴板）。
    @MainActor
    static func captureWithFallback(
        preferredAnchor: NSPoint? = nil,
        allowCopyFallback: Bool = true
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
        AXUIElementSetAttributeValue(
            appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue
        )
        AXUIElementSetAttributeValue(
            appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue
        )
        try? await Task.sleep(for: .milliseconds(150))
        if let capture = capture(preferredAnchor: preferredAnchor) {
            return capture
        }

        guard allowCopyFallback else {
            return nil
        }
        return await captureViaCopyCommand(preferredAnchor: preferredAnchor)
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
    private static func captureViaCopyCommand(preferredAnchor: NSPoint?) async -> SelectionCapture? {
        guard
            let application = NSWorkspace.shared.frontmostApplication,
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            let bundleID = application.bundleIdentifier,
            fallbackBundleIDs.contains(bundleID)
        else {
            return nil
        }

        let pasteboard = NSPasteboard.general
        let savedItems = pasteboard.pasteboardItems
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
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        var copiedText: String?
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(25))
            if pasteboard.changeCount != previousChangeCount {
                copiedText = pasteboard.string(forType: .string)
                break
            }
        }

        if pasteboard.changeCount != previousChangeCount {
            pasteboard.clearContents()
            if let savedItems, !savedItems.isEmpty {
                pasteboard.writeObjects(savedItems)
            }
        }

        guard let copiedText else {
            return nil
        }
        let text = copiedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 10_000 else {
            return nil
        }
        return SelectionCapture(
            text: text,
            anchor: mouseAnchor(preferredAnchor: preferredAnchor)
        )
    }

    static func clipboardText() -> String? {
        guard let value = NSPasteboard.general.string(forType: .string) else {
            return nil
        }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 10_000 else {
            return nil
        }
        return text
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
        var mutableRange = range
        guard let rangeAXValue = AXValueCreate(.cfRange, &mutableRange) else {
            return nil
        }

        var boundsValue: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                rangeAXValue,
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
}
