//
//  EDSInMemoryStore.swift
//  EDSSettingKit
//
//  测试 / 预览用的内存后端。无持久化、无跨进程可见性。
//

import Foundation

public final class EDSInMemoryStore: EDSSettingStore {
    private var storage: [EDSSettingAddress: EDSSettingStoredValue]
    /// 注入写失败（测试回滚路径）。返回非 nil 即抛出该错误。
    public var writeFailure: ((EDSSettingAddress) -> Error?)?
    /// 注入读失败（测试读取失败态与诊断）。返回非 nil 即抛出该错误。
    public var readFailure: ((EDSSettingAddress) -> Error?)?

    public init(_ initial: [EDSSettingAddress: EDSSettingStoredValue] = [:]) {
        self.storage = initial
    }

    public func readRaw(_ address: EDSSettingAddress) throws -> EDSSettingStoredValue? {
        if let error = readFailure?(address) { throw error }
        return storage[address]
    }

    public func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) throws {
        if let error = writeFailure?(address) { throw error }
        storage[address] = value
    }

    public func remove(at address: EDSSettingAddress) throws {
        if let error = writeFailure?(address) { throw error }
        storage.removeValue(forKey: address)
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

    /// 测试断言辅助：直接快照。
    public var snapshot: [EDSSettingAddress: EDSSettingStoredValue] {
        storage
    }
}
