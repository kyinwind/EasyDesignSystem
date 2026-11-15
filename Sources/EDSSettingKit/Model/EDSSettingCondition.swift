//
//  EDSSettingCondition.swift
//  EDSSettingKit
//
//  条件显隐：条件只回答"满不满足"，效果决定"满足之后发生什么"。
//  条件只读值、不读可见性，因此不可能成环，不需要环检测。
//

import Foundation

// MARK: - 条件

/// 一个可组合的条件。
///
/// 只提供五个原语：`equals / contains / all / any / not`。**不提供表达式字符串**——
/// 一旦可配置成表达式，调试成本会超过收益。
public struct EDSSettingCondition: Sendable {
    indirect enum Storage: Sendable {
        /// 某个 key 的当前值等于给定值（数值族之间允许无损互转）。
        case equals(address: EDSSettingAddress, value: EDSSettingStoredValue)
        /// 某个 key 的值（逗号分隔的多选串）包含给定 token。
        case contains(address: EDSSettingAddress, token: String)
        case all([EDSSettingCondition])
        case any([EDSSettingCondition])
        case not(EDSSettingCondition)
    }

    let storage: Storage

    private init(storage: Storage) {
        self.storage = storage
    }

    // MARK: 构造

    public static func equals<Value: EDSSettingValue>(
        _ key: EDSSettingKey<Value>,
        _ value: Value
    ) -> Self {
        .init(storage: .equals(address: key.address, value: value.settingStoredValue))
    }

    /// 多选值用逗号分隔（如 `"zh,en"`），按 token 精确匹配而不是子串匹配。
    public static func contains(_ key: EDSSettingKey<String>, _ token: String) -> Self {
        .init(storage: .contains(address: key.address, token: token))
    }

    public static func all(_ conditions: [Self]) -> Self {
        .init(storage: .all(conditions))
    }

    public static func any(_ conditions: [Self]) -> Self {
        .init(storage: .any(conditions))
    }

    public static func not(_ condition: Self) -> Self {
        .init(storage: .not(condition))
    }

    // MARK: 求值

    /// 用当前值求值。`lookup` 由会话提供，已经处理过"草稿优先"。
    public func isSatisfied(lookup: (EDSSettingAddress) -> EDSSettingStoredValue?) -> Bool {
        switch storage {
        case .equals(let address, let expected):
            guard let current = lookup(address) else { return false }
            if current == expected { return true }
            guard let coerced = EDSSettingValueRepair.coerce(current, to: expected.kind) else {
                return false
            }
            return coerced == expected

        case .contains(let address, let token):
            guard case .string(let raw)? = lookup(address) else { return false }
            let tokens = raw
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            return tokens.contains(token)

        case .all(let conditions):
            return conditions.allSatisfy { $0.isSatisfied(lookup: lookup) }

        case .any(let conditions):
            return conditions.contains { $0.isSatisfied(lookup: lookup) }

        case .not(let condition):
            return !condition.isSatisfied(lookup: lookup)
        }
    }

    /// 条件引用到的全部地址（声明期校验用）。
    var referencedAddresses: [EDSSettingAddress] {
        switch storage {
        case .equals(let address, _), .contains(let address, _):
            return [address]
        case .all(let conditions), .any(let conditions):
            return conditions.flatMap(\.referencedAddresses)
        case .not(let condition):
            return condition.referencedAddresses
        }
    }
}

// MARK: - 效果

public enum EDSSettingConditionEffect: String, Sendable, Hashable, CaseIterable {
    case hidden
    case shown
    case disabled
    case enabled
}

/// 条件 + 效果。四种效果共用同一条求值路径。
public struct EDSSettingVisibility: Sendable {
    public let condition: EDSSettingCondition
    public let effect: EDSSettingConditionEffect

    public init(condition: EDSSettingCondition, effect: EDSSettingConditionEffect) {
        self.condition = condition
        self.effect = effect
    }

    /// 便捷写法：满足条件时隐藏。
    public static func hiddenWhen(_ condition: EDSSettingCondition) -> Self {
        .init(condition: condition, effect: .hidden)
    }

    /// 便捷写法：满足条件时才显示。
    public static func shownWhen(_ condition: EDSSettingCondition) -> Self {
        .init(condition: condition, effect: .shown)
    }

    /// 便捷写法：满足条件时禁用（仍然显示）。
    public static func disabledWhen(_ condition: EDSSettingCondition) -> Self {
        .init(condition: condition, effect: .disabled)
    }

    /// 便捷写法：满足条件时才可用。
    public static func enabledWhen(_ condition: EDSSettingCondition) -> Self {
        .init(condition: condition, effect: .enabled)
    }
}
