import Foundation

public enum RichTextMode: String, CaseIterable, Sendable {
    case none, simple, enhanced

    public var displayName: String {
        switch self {
        case .none: "不保留"
        case .simple: "简单保留"
        case .enhanced: "增强保留"
        }
    }
}

public enum GlobalShortcutOption: String, CaseIterable, Codable, Sendable {
    case optionD
    case controlOptionT
    case commandShiftT
    case disabled

    public var displayName: String {
        switch self {
        case .optionD:
            "⌥D"
        case .controlOptionT:
            "⌃⌥T"
        case .commandShiftT:
            "⇧⌘T"
        case .disabled:
            "关闭"
        }
    }
}

/// 划词黑名单条目：这些应用里选中文字不自动弹出翻译。
public struct BlacklistedApp: Codable, Equatable, Identifiable, Hashable, Sendable {
    public let bundleID: String
    public let name: String

    public var id: String { bundleID }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

public final class AppSettings: @unchecked Sendable {
    public static let textMaxLinesRange = 2...20
    public static let defaultTextMaxLines = 5

    public static func clampedTextMaxLines(_ value: Int) -> Int {
        min(max(value, textMaxLinesRange.lowerBound), textMaxLinesRange.upperBound)
    }

    private enum Key {
        static let targetLanguage = "targetLanguageCode"
        static let service = "translationService"
        static let shortcut = "globalShortcut"
        static let onboardingCompleted = "onboardingCompleted"
        static let selectionTranslationEnabled = "selectionTranslationEnabled"
        static let richTextEnabled = "richTextEnabled"
        static let richTextMode = "richTextMode"
        static let selectionBlacklist = "selectionBlacklist"
        static let selectionResultMaxLines = "selectionResultMaxLines"
        static let mainInputMaxLines = "mainInputMaxLines"
        static let mainOutputMaxLines = "mainOutputMaxLines"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var targetLanguageCode: String? {
        get { defaults.string(forKey: Key.targetLanguage) }
        set { defaults.set(newValue, forKey: Key.targetLanguage) }
    }

    public var service: TranslationService {
        get {
            guard
                let rawValue = defaults.string(forKey: Key.service),
                let service = TranslationService(rawValue: rawValue)
            else {
                return .doubao
            }
            return service
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.service)
        }
    }

    public var shortcut: GlobalShortcutOption {
        get {
            guard
                let rawValue = defaults.string(forKey: Key.shortcut),
                let shortcut = GlobalShortcutOption(rawValue: rawValue)
            else {
                return .optionD
            }
            return shortcut
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.shortcut)
        }
    }

    public var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Key.onboardingCompleted) }
        set { defaults.set(newValue, forKey: Key.onboardingCompleted) }
    }

    public var richTextMode: RichTextMode {
        get {
            if let value = defaults.string(forKey: Key.richTextMode) {
                return RichTextMode(rawValue: value) ?? .none
            }
            return defaults.bool(forKey: Key.richTextEnabled) ? .enhanced : .none
        }
        set { defaults.set(newValue.rawValue, forKey: Key.richTextMode) }
    }

    /// 划词总开关，默认开启。
    public var selectionTranslationEnabled: Bool {
        get {
            guard defaults.object(forKey: Key.selectionTranslationEnabled) != nil else {
                return true
            }
            return defaults.bool(forKey: Key.selectionTranslationEnabled)
        }
        set { defaults.set(newValue, forKey: Key.selectionTranslationEnabled) }
    }

    /// 划词黑名单：这些应用里选中文字不自动弹出翻译。
    public var selectionBlacklist: [BlacklistedApp] {
        get {
            guard
                let data = defaults.data(forKey: Key.selectionBlacklist),
                let apps = try? JSONDecoder().decode([BlacklistedApp].self, from: data)
            else {
                return []
            }
            return apps
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.selectionBlacklist)
        }
    }

    public var selectionResultMaxLines: Int {
        get { maxLines(forKey: Key.selectionResultMaxLines) }
        set { defaults.set(Self.clampedTextMaxLines(newValue), forKey: Key.selectionResultMaxLines) }
    }

    public var mainInputMaxLines: Int {
        get { maxLines(forKey: Key.mainInputMaxLines) }
        set { defaults.set(Self.clampedTextMaxLines(newValue), forKey: Key.mainInputMaxLines) }
    }

    public var mainOutputMaxLines: Int {
        get { maxLines(forKey: Key.mainOutputMaxLines) }
        set { defaults.set(Self.clampedTextMaxLines(newValue), forKey: Key.mainOutputMaxLines) }
    }

    private func maxLines(forKey key: String) -> Int {
        guard defaults.object(forKey: key) != nil else {
            return Self.defaultTextMaxLines
        }
        return Self.clampedTextMaxLines(defaults.integer(forKey: key))
    }
}
