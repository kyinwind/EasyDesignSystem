//
//  EDSSettingSource.swift
//  EDSSettingKit
//
//  键、存储域、地址、值源。
//  值源是"控件挂在什么上面"：`.stored` 走 UserDefaults 等后端，`.computed` 走任意 get/set（系统状态）。
//

import Foundation

// MARK: - 存储域

/// 存储域标识。`standard` 是默认域；`suite(_:)` 用于 App Group 等共享域。
public struct EDSSettingStoreID: Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public static let standard = EDSSettingStoreID(rawValue: "standard")

    public static func suite(_ name: String) -> EDSSettingStoreID {
        EDSSettingStoreID(rawValue: "suite:\(name)")
    }

    /// 对应的 `UserDefaults` suite 名；`nil` 表示标准域。
    public var suiteName: String? {
        guard rawValue.hasPrefix("suite:") else { return nil }
        return String(rawValue.dropFirst("suite:".count))
    }
}

// MARK: - 地址

/// 值实际落在哪里。**与设置项身份（item id）分开**：一个 item 只对应一个地址，但地址不依赖 item。
public enum EDSSettingAddress: Hashable, Sendable {
    case stored(store: EDSSettingStoreID, name: String)
    case computed(id: String)

    /// 存储域；computed 地址没有存储域。
    public var storeID: EDSSettingStoreID? {
        if case .stored(let store, _) = self { return store }
        return nil
    }

    public var computedID: String? {
        if case .computed(let id) = self { return id }
        return nil
    }

    public var itemDebugDescription: String {
        switch self {
        case .stored(let store, let name):
            return store == .standard ? name : "\(store.rawValue)/\(name)"
        case .computed(let id):
            return "computed:\(id)"
        }
    }
}

// MARK: - 键

/// 持久化键。`name` 完全由宿主命名，库不加前缀、不做命名空间隔离。
public struct EDSSettingKey<Value: EDSSettingValue>: Hashable, Sendable {
    public let name: String
    public let defaultValue: Value
    public let store: EDSSettingStoreID

    public init(_ name: String, default defaultValue: Value, store: EDSSettingStoreID = .standard) {
        self.name = name
        self.defaultValue = defaultValue
        self.store = store
    }

    public var address: EDSSettingAddress {
        .stored(store: store, name: name)
    }

    public var storedDefault: EDSSettingStoredValue {
        defaultValue.settingStoredValue
    }
}

// MARK: - 计算型值源

/// 计算型值源：读取可抛错，写入可抛错，可选支持"恢复默认"。
///
/// 只用于**系统状态**（开机自启、授权、扩展状态）。需要参与暂存提交的后端（如 Keychain）
/// 应实现 `EDSSettingStore` 并用 `.stored` 地址，而不是塞进 computed。
public struct EDSSettingComputedSource<Value: EDSSettingValue> {
    public let id: String
    public let read: () throws -> Value
    public let write: (Value) throws -> Void
    public let defaultValue: Value?
    public let reset: (() throws -> Void)?

    public init(
        id: String,
        defaultValue: Value? = nil,
        reset: (() throws -> Void)? = nil,
        read: @escaping () throws -> Value,
        write: @escaping (Value) throws -> Void
    ) {
        self.id = id
        self.defaultValue = defaultValue
        self.reset = reset
        self.read = read
        self.write = write
    }
}

// MARK: - 值源

/// 控件挂在什么上面。
public enum EDSSettingSource<Value: EDSSettingValue> {
    case stored(EDSSettingKey<Value>)
    case computed(EDSSettingComputedSource<Value>)

    public var address: EDSSettingAddress {
        switch self {
        case .stored(let key):
            return key.address
        case .computed(let source):
            return .computed(id: source.id)
        }
    }

    public var kind: EDSSettingValueKind {
        Value.settingKind
    }

    /// 默认值；computed 未声明默认值时为 nil（不支持"恢复默认"）。
    public var storedDefault: EDSSettingStoredValue? {
        switch self {
        case .stored(let key):
            return key.storedDefault
        case .computed(let source):
            return source.defaultValue?.settingStoredValue
        }
    }

    public var isComputed: Bool {
        if case .computed = self { return true }
        return false
    }

    public var computedID: String? {
        if case .computed(let source) = self { return source.id }
        return nil
    }

    /// 便捷构造：`.stored` 是绝对多数，给一个短写法。
    public static func key(_ key: EDSSettingKey<Value>) -> Self { .stored(key) }

    /// 便捷构造：省掉 `EDSSettingComputedSource` 这层包装。
    public static func computed(
        id: String,
        defaultValue: Value? = nil,
        reset: (() throws -> Void)? = nil,
        read: @escaping () throws -> Value,
        write: @escaping (Value) throws -> Void
    ) -> Self {
        .computed(EDSSettingComputedSource(
            id: id,
            defaultValue: defaultValue,
            reset: reset,
            read: read,
            write: write
        ))
    }
}

// MARK: - 擦除后的值源（库内部）

/// 会话内部只与擦除形态打交道：按地址读写、按种类校验。
enum EDSSettingErasedSource {
    case stored(store: EDSSettingStoreID, name: String, defaultValue: EDSSettingStoredValue)
    case computed(
        id: String,
        defaultValue: EDSSettingStoredValue?,
        read: () throws -> EDSSettingStoredValue,
        write: (EDSSettingStoredValue) throws -> Void,
        reset: (() throws -> Void)?
    )

    var address: EDSSettingAddress {
        switch self {
        case .stored(let store, let name, _):
            return .stored(store: store, name: name)
        case .computed(let id, _, _, _, _):
            return .computed(id: id)
        }
    }

    var isComputed: Bool {
        if case .computed = self { return true }
        return false
    }

    var storedDefault: EDSSettingStoredValue? {
        switch self {
        case .stored(_, _, let defaultValue):
            return defaultValue
        case .computed(_, let defaultValue, _, _, _):
            return defaultValue
        }
    }
}

extension EDSSettingSource {
    var erased: EDSSettingErasedSource {
        switch self {
        case .stored(let key):
            return .stored(store: key.store, name: key.name, defaultValue: key.storedDefault)
        case .computed(let source):
            return .computed(
                id: source.id,
                defaultValue: source.defaultValue?.settingStoredValue,
                read: { try source.read().settingStoredValue },
                write: { stored in
                    guard let value = Value.settingValue(from: stored) else {
                        throw EDSSettingError.valueTypeMismatch(
                            address: .computed(id: source.id),
                            expected: Value.settingKind,
                            actual: stored.kind
                        )
                    }
                    try source.write(value)
                },
                reset: source.reset
            )
        }
    }
}
