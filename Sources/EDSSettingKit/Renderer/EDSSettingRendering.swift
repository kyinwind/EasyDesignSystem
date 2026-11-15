//
//  EDSSettingRendering.swift
//  EDSSettingKit
//
//  渲染基础：文案解析、语义色映射、内置文案。
//

import SwiftUI
import EasyDesignSystem

// MARK: - 文案解析

extension EDSSettingText {

    /// `.key` 交给 SwiftUI 延迟解析；`.string` 按原文显示（宿主已完成本地化，避免二次查表）。
    func resolved() -> Text {
        switch self {
        case .key(let key, let bundle):
            return Text(key, bundle: bundle)
        case .string(let value):
            return Text(verbatim: value)
        }
    }

    /// 需要纯字符串的场景（占位符、无障碍值）。
    var plainString: String {
        switch self {
        case .string(let value):
            return value
        case .key:
            return ""
        }
    }
}

// MARK: - 语义色

extension EDSSettingIconRole {
    func color(in colors: EDSAdaptiveColors) -> Color {
        switch self {
        case .brand: return colors.primary
        case .success: return colors.success
        case .warning: return colors.warning
        case .danger: return colors.danger
        case .neutral: return colors.textSecondary
        }
    }

    var badgeStyle: EDSBadge.Style {
        switch self {
        case .brand: return .accent
        case .success: return .success
        case .warning: return .warning
        case .danger: return .danger
        case .neutral: return .neutral
        }
    }
}

// MARK: - 内置文案

enum EDSSettingBuiltIn {
    static func text(_ key: String) -> Text {
        Text(LocalizedStringKey(key), bundle: .module)
    }

    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), bundle: .module)
    }

    static var apply: Text { text("settingkit.apply") }
    static var revert: Text { text("settingkit.revert") }
    static var reset: Text { text("settingkit.reset") }
    static var cancel: Text { text("settingkit.cancel") }
    static var retry: Text { text("settingkit.retry") }
    static var keepDraft: Text { text("settingkit.conflict.keepDraft") }
    static var loadLatest: Text { text("settingkit.conflict.loadLatest") }
    static var readFailed: Text { text("settingkit.readFailed") }
    static var conflictBlocked: Text { text("settingkit.conflict.blocked") }
    static var reconciliation: Text { text("settingkit.reconciliation.message") }
}
