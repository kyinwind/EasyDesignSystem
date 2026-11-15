//
//  EDSSettingValue.swift
//  EDSSettingKit
//
//  值类型：可在设置里持久化的最小集合。
//  只支持 Bool / Int / Double / String，其余（枚举、日期、URL）由宿主以 rawValue / String 表达。
//

import Foundation

// MARK: - 值种类

/// 值的运行时种类。用于类型漂移检测与 UserDefaults 的 NSNumber 反解。
public enum EDSSettingValueKind: String, Hashable, Sendable, CaseIterable {
    case bool
    case int
    case double
    case string

    /// 是否属于数值族（int / double 之间允许无损互转）。
    public var isNumeric: Bool {
        self == .int || self == .double
    }
}

// MARK: - 类型擦除后的值

/// 类型擦除后的存取值。`nil` 语义由调用方用 `Optional<Self>` 表达（nil = 不存在）。
public enum EDSSettingStoredValue: Hashable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)

    public var kind: EDSSettingValueKind {
        switch self {
        case .bool: return .bool
        case .int: return .int
        case .double: return .double
        case .string: return .string
        }
    }

    /// 用于日志与诊断的稳定描述。
    public var debugDescription: String {
        switch self {
        case .bool(let value): return "bool(\(value))"
        case .int(let value): return "int(\(value))"
        case .double(let value): return "double(\(value))"
        case .string(let value): return "string(\(value))"
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        default: return nil
        }
    }

    public var intValue: Int? {
        if case .int(let value) = self { return value }
        return nil
    }

    public var doubleValue: Double? {
        if case .double(let value) = self { return value }
        return nil
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}

// MARK: - 值协议

/// 可持久化的设置值。
///
/// 协议只承担三件事：运行时种类、擦除成 `EDSSettingStoredValue`、从擦除形态还原。
/// 具体类型的合法性由泛型约束在编译期保证（`EDSSettingKey<Bool>` 不可能配 `.string`）。
public protocol EDSSettingValue: Hashable, Sendable {
    static var settingKind: EDSSettingValueKind { get }
    var settingStoredValue: EDSSettingStoredValue { get }

    /// 从擦除形态还原。类型不兼容时返回 nil（调用方应回落到默认值并标记 `.repaired`）。
    static func settingValue(from stored: EDSSettingStoredValue) -> Self?
}

extension Bool: EDSSettingValue {
    public static var settingKind: EDSSettingValueKind { .bool }
    public var settingStoredValue: EDSSettingStoredValue { .bool(self) }

    public static func settingValue(from stored: EDSSettingStoredValue) -> Bool? {
        // 严格按种类还原；跨种类由 EDSSettingValueRepair 处理，这样能准确标记 `.repaired`。
        if case .bool(let value) = stored { return value }
        return nil
    }
}

extension Int: EDSSettingValue {
    public static var settingKind: EDSSettingValueKind { .int }
    public var settingStoredValue: EDSSettingStoredValue { .int(self) }

    public static func settingValue(from stored: EDSSettingStoredValue) -> Int? {
        if case .int(let value) = stored { return value }
        return nil
    }
}

extension Double: EDSSettingValue {
    public static var settingKind: EDSSettingValueKind { .double }
    public var settingStoredValue: EDSSettingStoredValue { .double(self) }

    public static func settingValue(from stored: EDSSettingStoredValue) -> Double? {
        if case .double(let value) = stored { return value }
        return nil
    }
}

extension String: EDSSettingValue {
    public static var settingKind: EDSSettingValueKind { .string }
    public var settingStoredValue: EDSSettingStoredValue { .string(self) }

    public static func settingValue(from stored: EDSSettingStoredValue) -> String? {
        if case .string(let value) = stored { return value }
        return nil
    }
}

// MARK: - 修复

/// 类型漂移的修复策略。
///
/// `UserDefaults` 把 `Int` 与 `Double` 都存成 `NSNumber`，读回来时无法区分
/// `3` 与 `3.0`。所以数值族之间必须允许无损互转，否则"用户明明存过值却读到默认值"。
public enum EDSSettingValueRepair {
    /// 尝试把存储值修补成期望种类。不可修补时返回 nil。
    public static func coerce(_ stored: EDSSettingStoredValue, to kind: EDSSettingValueKind) -> EDSSettingStoredValue? {
        if stored.kind == kind { return stored }

        switch (stored, kind) {
        case (.int(let value), .double):
            return .double(Double(value))
        case (.double(let value), .int):
            guard value.rounded() == value, value.magnitude < 9_007_199_254_740_992 else { return nil }
            return .int(Int(value))
        case (.bool(let value), .int):
            return .int(value ? 1 : 0)
        case (.int(let value), .bool):
            return .bool(value != 0)
        case (.bool(let value), .double):
            return .double(value ? 1 : 0)
        case (.double(let value), .bool):
            return .bool(value != 0)
        default:
            return nil
        }
    }
}
