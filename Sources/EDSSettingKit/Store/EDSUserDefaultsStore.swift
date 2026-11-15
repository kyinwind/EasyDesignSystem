//
//  EDSUserDefaultsStore.swift
//  EDSSettingKit
//
//  默认后端。`standard` 与 App Group suite 都支持。
//  注意：UserDefaults 逐 key 写入会逐 key 通知，因此"批次只广播一次"是 session 的契约，
//  不是存储层的事务保证。
//

import Foundation
import CoreFoundation

public final class EDSUserDefaultsStore: EDSSettingStore {
    private let base: UserDefaults
    private let suiteOverride: [EDSSettingStoreID: UserDefaults]

    public init(base: UserDefaults = .standard) {
        self.base = base
        self.suiteOverride = [:]
    }

    /// 显式注入 suite（测试或需要固定实例时使用）。
    public init(base: UserDefaults = .standard, suites: [EDSSettingStoreID: UserDefaults]) {
        self.base = base
        self.suiteOverride = suites
    }

    private func defaults(for store: EDSSettingStoreID) -> UserDefaults {
        if let injected = suiteOverride[store] { return injected }
        if let suiteName = store.suiteName,
           let defaults = UserDefaults(suiteName: suiteName) {
            return defaults
        }
        return base
    }

    // MARK: EDSSettingStore

    public func readRaw(_ address: EDSSettingAddress) throws -> EDSSettingStoredValue? {
        guard case .stored(let store, let name) = address else {
            throw EDSSettingError.unsupported("UserDefaults 不能承载 computed 地址")
        }
        guard let object = defaults(for: store).object(forKey: name) else { return nil }
        return Self.decode(object)
    }

    public func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) throws {
        guard case .stored(let store, let name) = address else {
            throw EDSSettingError.unsupported("UserDefaults 不能承载 computed 地址")
        }
        defaults(for: store).set(Self.encode(value), forKey: name)
    }

    public func remove(at address: EDSSettingAddress) throws {
        guard case .stored(let store, let name) = address else {
            throw EDSSettingError.unsupported("UserDefaults 不能承载 computed 地址")
        }
        defaults(for: store).removeObject(forKey: name)
    }

    public func commitBatch(_ changes: [EDSSettingErasedChange]) throws {
        for change in changes {
            if let value = change.value {
                try writeRaw(value, to: change.address)
            } else {
                try remove(at: change.address)
            }
        }
    }

    // MARK: 编解码

    /// `UserDefaults` 只认 `NSNumber` / `String` 等属性列表类型；
    /// `Int` 与 `Double` 都落成 `NSNumber`，无法区分 `3` 与 `3.0`——这就是修复策略存在的理由。
    static func encode(_ value: EDSSettingStoredValue) -> Any {
        switch value {
        case .bool(let value): return value
        case .int(let value): return value
        case .double(let value): return value
        case .string(let value): return value
        }
    }

    static func decode(_ object: Any) -> EDSSettingStoredValue? {
        if let string = object as? String {
            return .string(string)
        }
        guard let number = object as? NSNumber else {
            return nil
        }
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return .bool(number.boolValue)
        }
        let double = number.doubleValue
        if double.rounded() == double, double.magnitude < 9_007_199_254_740_992 {
            return .int(number.intValue)
        }
        return .double(double)
    }
}
