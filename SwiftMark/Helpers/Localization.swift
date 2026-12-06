import SwiftUI

// MARK: - App appearance

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func title(_ loc: Localizer) -> String {
        switch self {
        case .system: return loc("System")
        case .light: return loc("Light")
        case .dark: return loc("Dark")
        }
    }
}

// MARK: - App language

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english
    case chinese

    var id: String { rawValue }

    /// The concrete language code ("en" / "zh") this option resolves to.
    var code: String {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("zh") ? "zh" : "en"
        case .english:
            return "en"
        case .chinese:
            return "zh"
        }
    }

    func title(_ loc: Localizer) -> String {
        switch self {
        case .system: return loc("System")
        case .english: return "English"
        case .chinese: return "中文"
        }
    }
}

// MARK: - Localizer

/// Resolves UI strings for the currently selected language.
/// English is the source language, so missing keys fall back to the key itself.
struct Localizer {
    var code: String

    func callAsFunction(_ key: String) -> String {
        guard code == "zh" else { return key }
        return L10n.zh[key] ?? key
    }
}

private struct LocalizerKey: EnvironmentKey {
    static let defaultValue = Localizer(code: "en")
}

extension EnvironmentValues {
    var loc: Localizer {
        get { self[LocalizerKey.self] }
        set { self[LocalizerKey.self] = newValue }
    }
}

// MARK: - Shared strings (used by engines and menus outside the view tree)

enum L10n {
    /// Updated by the app root whenever the language setting changes.
    nonisolated(unsafe) static var languageCode: String = AppLanguage.system.code

    static func t(_ key: String) -> String {
        guard languageCode == "zh" else { return key }
        return zh[key] ?? key
    }

    static let zh: [String: String] = [
        // Tabs
        "Disk": "磁盘",
        "Memory": "内存",

        // Common
        "All": "全部",
        "Stop": "停止",
        "Read": "读取",
        "Write": "写入",
        "Done": "完成",
        "Preparing": "准备中",
        "Interval": "间隔",
        "second": "秒",
        "Sequential": "顺序",
        "Random": "随机",
        "Auto": "自动",

        // Disk configuration
        "No Drive Selected": "未选择磁盘",
        "Iterations": "迭代次数",
        "Test Size": "测试大小",
        "Drive": "驱动器",
        "Free": "可用",
        "Unit": "单位",
        "Data": "数据",
        "Seq QD": "顺序 QD",
        "Rnd QD": "随机 QD",
        "0 Fill": "零填充",

        // Memory configuration
        "Operation": "操作",
        "Seq T": "顺序线程",
        "Rnd T": "随机线程",
        "Latency": "延迟",
        "Latency (pointer chase)": "延迟（指针追逐）",
        "Page-local": "页内局部",
        "Target": "目标",
        "Main Memory": "主内存",

        // Settings
        "Settings": "设置",
        "About SwiftMark": "关于 SwiftMark",
        "Appearance": "外观",
        "Language": "语言",
        "System": "系统",
        "Light": "浅色",
        "Dark": "深色",
        "General": "通用",
        "Duration": "时长",
        "Unlimited": "不限",
        "Read-only": "只读",

        // Errors
        "The selected volume is not writable.": "所选磁盘不可写。",
        "Not enough free space on the selected volume.": "所选磁盘可用空间不足。",
        "Failed to allocate the test buffer.": "无法分配测试缓冲区。",
        "Failed to prepare the test file (error %d).": "无法创建测试文件（错误 %d）。",
        "Failed to write the test file.": "无法写入测试文件。",
        "I/O error (error %d).": "I/O 错误（错误 %d）。",
        "Memory prepare failed (error %d).": "内存测试准备失败（错误 %d）。",
        "Memory read verification failed.": "内存读取校验失败。",
        "Memory write verification failed.": "内存写入校验失败。",

        // Environment warnings
        "Low Power Mode is on. Results may be lower than normal.": "低电量模式已开启，性能结果可能偏低。",
        "The system is thermally throttled. Results may be lower than normal.": "系统因温度过高而降频，性能结果可能偏低。",
    ]
}
