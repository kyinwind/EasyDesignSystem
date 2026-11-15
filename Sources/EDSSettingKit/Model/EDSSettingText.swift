//
//  EDSSettingText.swift
//  EDSSettingKit
//
//  文案、图标、行内装饰。
//  文案刻意区分两种求值时机：`.key` 延迟解析（跟随系统语言），`.string` 立即求值（宿主自管语言）。
//

import Foundation
import SwiftUI

// MARK: - 文案

/// 设置页文案。
///
/// 两种 case 不是风格差异，而是**求值时机差异**：
/// - `.key`：交给 SwiftUI 解析，切换系统语言自动跟随；
/// - `.string`：构造声明时就已成字符串，App 内切语言后**不会自动变**，
///   必须让声明在每次渲染时重建（或对页面用 `update(page:policy:)` 热更新）。
public enum EDSSettingText: Equatable {
    case key(LocalizedStringKey, bundle: Bundle? = nil)
    case string(String)

    /// 便捷构造：直接写字符串字面量时按本地化 key 处理。
    public static func localized(_ key: String) -> EDSSettingText {
        .key(LocalizedStringKey(key))
    }
}

extension EDSSettingText: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .key(LocalizedStringKey(value))
    }
}

// MARK: - 图标

/// 图标语义角色。映射到 EDS 语义色，**不接受裸 `Color`**。
public enum EDSSettingIconRole: String, Hashable, Sendable, CaseIterable {
    case brand
    case success
    case warning
    case danger
    case neutral
}

public struct EDSSettingIcon: Hashable {
    public let systemName: String
    public let role: EDSSettingIconRole

    public init(systemName: String, role: EDSSettingIconRole = .brand) {
        self.systemName = systemName
        self.role = role
    }
}

// MARK: - 行内装饰

/// 行尾的最小装饰。任意组合的附加视图走 `custom(id:)`，不塞进声明模型。
public enum EDSSettingAccessory {
    /// 状态徽标（P0）：已授权 / 未授权。
    case badge(EDSSettingText, role: EDSSettingIconRole)
    /// 语义色预览块（P1 渲染；P0 出现时渲染占位）。
    case swatches([EDSSettingIconRole])
}

// MARK: - 文本输入类型

public enum EDSTextKind: String, Hashable, Sendable, CaseIterable {
    case plain
    case secure
    case url
    case path
    case numeric
}

// MARK: - 选项与控件样式

public struct EDSSettingOption: Equatable {
    public let value: String
    public let title: EDSSettingText
    public let symbol: String?
    /// 搜索用的额外关键词。`.key` 文案拿不到明文，长列表要可搜索就得补这里。
    public let keywords: [String]

    public init(
        value: String,
        title: EDSSettingText,
        symbol: String? = nil,
        keywords: [String] = []
    ) {
        self.value = value
        self.title = title
        self.symbol = symbol
        self.keywords = keywords
    }
}

public enum EDSChoiceStyle: String, Hashable, Sendable, CaseIterable {
    case menu
    case segmented
    case inlineList
    /// 独立的可搜索选择页（P1）。行上显示当前值 + chevron，点进去是长列表。
    case page
}

public enum EDSNumberStyle: String, Hashable, Sendable, CaseIterable {
    case slider
    case stepper
}
