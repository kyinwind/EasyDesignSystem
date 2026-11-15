//
//  EDSSettingDeclaration.swift
//  EDSSettingKit
//
//  声明层：页面 / 分组 / 行 / 提交边界。
//  声明是不可变的、可共享的、可测试的；所有可变状态集中在 session。
//

import Foundation

// MARK: - 提交策略

/// 页面 / 分组的提交策略。默认 `.immediate`：忘了写也应该得到最常见的正确行为。
public enum EDSCommitPolicy: Hashable, Sendable {
    case immediate
    case staged(scope: EDSCommitScope)
}

/// 声明期的作用域：此刻还不知道 section id。
public enum EDSCommitScope: Hashable, Sendable {
    case section
    case page
}

/// 运行期的提交目标：**必须带 section id**，否则"提交哪一节"说不清。
public enum EDSCommitTarget: Hashable, Sendable {
    case section(String)
    case page

    public var sectionID: String? {
        if case .section(let id) = self { return id }
        return nil
    }
}

// MARK: - 分组样式

/// 分组外观。三个存量宿主里两种形态都存在，必须都支持。
public enum EDSSettingSectionStyle: Hashable, Sendable {
    /// 无背景：`EDSSectionTitle` + 行 + `Divider`（RightClickMate / VideoHero）
    case plain
    /// 卡片：`EDSGroup`（TTSMate）
    case carded
}

// MARK: - 校验

public enum EDSSettingIssueSeverity: String, Hashable, Sendable {
    case warning
    case blocking
}

/// 校验问题。`message` 是 `EDSSettingText`（可能携带 `LocalizedStringKey`，不可 Sendable），
/// 但实例不可变、只在主线程读取，因此显式声明 `@unchecked Sendable`，
/// 以便 `EDSSettingError`（Error 隐含 Sendable）能携带它。
public struct EDSSettingIssue: Identifiable, Equatable, @unchecked Sendable {
    public let id: String
    public let itemID: String?
    public let severity: EDSSettingIssueSeverity
    public let message: EDSSettingText

    public init(
        id: String = UUID().uuidString,
        itemID: String? = nil,
        severity: EDSSettingIssueSeverity,
        message: EDSSettingText
    ) {
        self.id = id
        self.itemID = itemID
        self.severity = severity
        self.message = message
    }
}

/// 校验器拿到的只读草稿视图。只读是刻意的：校验器不允许改状态。
public struct EDSSettingDraftReading {
    private let values: [EDSSettingAddress: EDSSettingStoredValue]
    private let defaults: [EDSSettingAddress: EDSSettingStoredValue]
    private let visible: (String) -> Bool
    private let enabled: (String) -> Bool

    init(
        values: [EDSSettingAddress: EDSSettingStoredValue],
        defaults: [EDSSettingAddress: EDSSettingStoredValue],
        visible: @escaping (String) -> Bool = { _ in true },
        enabled: @escaping (String) -> Bool = { _ in true }
    ) {
        self.values = values
        self.defaults = defaults
        self.visible = visible
        self.enabled = enabled
    }

    /// 该行当前是否可见。校验器据此决定"要不要检查看不见的项"——这是业务判断，库不替它猜。
    public func isVisible(itemID: String) -> Bool { visible(itemID) }

    /// 该行当前是否可用（`disabled` / `enabled` 效果）。
    public func isEnabled(itemID: String) -> Bool { enabled(itemID) }

    public func value<Value: EDSSettingValue>(_ key: EDSSettingKey<Value>) -> Value {
        let address = key.address
        if let stored = values[address], let value = Value.settingValue(from: stored) {
            return value
        }
        return key.defaultValue
    }

    public func value<Value: EDSSettingValue>(_ source: EDSSettingSource<Value>) -> Value? {
        switch source {
        case .stored(let key):
            return value(key)
        case .computed(let computed):
            guard let stored = values[.computed(id: computed.id)],
                  let value = Value.settingValue(from: stored) else { return nil }
            return value
        }
    }
}

public protocol EDSSettingSectionValidating {
    func validate(_ draft: EDSSettingDraftReading) -> [EDSSettingIssue]
}

public protocol EDSSettingPageValidating {
    func validate(_ draft: EDSSettingDraftReading) -> [EDSSettingIssue]
}

// MARK: - 行

public struct EDSSettingItem: Identifiable {
    public let id: String
    public let title: EDSSettingText
    public let subtitle: EDSSettingText?
    public let icon: EDSSettingIcon?
    public let control: EDSSettingControl
    /// 条件显隐 / 禁用（P1）。`nil` = 恒可见且可用。
    public let visibility: EDSSettingVisibility?
    public let accessory: EDSSettingAccessory?
    public let isDisabled: Bool
    /// 窗口回到前台时是否重读（系统状态类行需要）。
    public let refreshesOnActivate: Bool

    public init(
        id: String,
        title: EDSSettingText,
        subtitle: EDSSettingText? = nil,
        icon: EDSSettingIcon? = nil,
        control: EDSSettingControl,
        visibility: EDSSettingVisibility? = nil,
        accessory: EDSSettingAccessory? = nil,
        isDisabled: Bool = false,
        refreshesOnActivate: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.control = control
        self.visibility = visibility
        self.accessory = accessory
        self.isDisabled = isDisabled
        self.refreshesOnActivate = refreshesOnActivate
    }
}

// MARK: - 分组

public struct EDSSettingSection: Identifiable {
    public let id: String
    public let header: EDSSettingText?
    public let footer: EDSSettingText?
    public let style: EDSSettingSectionStyle
    public let items: [EDSSettingItem]
    public let commit: EDSCommitPolicy?
    public let validator: (any EDSSettingSectionValidating)?

    public init(
        id: String,
        header: EDSSettingText? = nil,
        footer: EDSSettingText? = nil,
        style: EDSSettingSectionStyle = .carded,
        items: [EDSSettingItem],
        commit: EDSCommitPolicy? = nil,
        validator: (any EDSSettingSectionValidating)? = nil
    ) {
        self.id = id
        self.header = header
        self.footer = footer
        self.style = style
        self.items = items
        self.commit = commit
        self.validator = validator
    }
}

// MARK: - 页面

public struct EDSSettingPage: Identifiable {
    public let id: String
    public let title: EDSSettingText?
    public let subtitle: EDSSettingText?
    public let sections: [EDSSettingSection]
    public let commit: EDSCommitPolicy
    public let validator: (any EDSSettingPageValidating)?
    /// 声明版本。默认 1；升版本时提供 `migrations` 链。
    public let schemaVersion: Int
    public let migrations: [EDSSettingMigration]

    public init(
        id: String,
        title: EDSSettingText? = nil,
        subtitle: EDSSettingText? = nil,
        sections: [EDSSettingSection],
        commit: EDSCommitPolicy = .immediate,
        validator: (any EDSSettingPageValidating)? = nil,
        schemaVersion: Int = 1,
        migrations: [EDSSettingMigration] = []
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.sections = sections
        self.commit = commit
        self.validator = validator
        self.schemaVersion = schemaVersion
        self.migrations = migrations
    }
}

// MARK: - 派生

extension EDSSettingPage {
    /// 所有行（按声明顺序）。
    public var allItems: [EDSSettingItem] {
        sections.flatMap(\.items)
    }

    /// 是否包含需要导航栈的行（`.choice(.page)`）。
    public var requiresNavigationStack: Bool {
        allItems.contains { item in
            if case .choice(_, .page, _) = item.control { return true }
            return false
        }
    }

    /// 某一行所属的提交目标；`nil` 表示即时提交。
    public func commitTarget(forSectionID sectionID: String) -> EDSCommitTarget? {
        guard let section = sections.first(where: { $0.id == sectionID }) else { return nil }
        switch section.commit ?? commit {
        case .immediate:
            return nil
        case .staged(let scope):
            switch scope {
            case .section:
                return .section(sectionID)
            case .page:
                return .page
            }
        }
    }

    /// 某个地址所属的提交目标。
    public func commitTarget(for address: EDSSettingAddress) -> EDSCommitTarget? {
        for section in sections {
            for item in section.items where item.control.address == address {
                return commitTarget(forSectionID: section.id)
            }
        }
        return nil
    }

    /// 行 id → 提交目标。
    public var commitTargetsByItemID: [String: EDSCommitTarget] {
        var result: [String: EDSCommitTarget] = [:]
        for section in sections {
            let target = commitTarget(forSectionID: section.id)
            guard let target else { continue }
            for item in section.items {
                result[item.id] = target
            }
        }
        return result
    }
}
