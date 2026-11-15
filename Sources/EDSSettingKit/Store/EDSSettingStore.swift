//
//  EDSSettingStore.swift
//  EDSSettingKit
//
//  存储协议与错误契约。
//  核心操作用"地址 + 擦除值"，泛型便利方法由协议扩展提供。
//

import Foundation

// MARK: - 读取结果

public enum EDSSettingValueSource: String, Hashable, Sendable {
    case stored
    case defaulted
    case repaired
}

public struct EDSSettingRead<Value: EDSSettingValue> {
    public let value: Value
    public let source: EDSSettingValueSource

    public init(value: Value, source: EDSSettingValueSource) {
        self.value = value
        self.source = source
    }
}

// MARK: - 变更

/// 一次擦除后的变更。`value == nil` 表示移除。
public struct EDSSettingErasedChange: Hashable, Sendable {
    public let address: EDSSettingAddress
    public let value: EDSSettingStoredValue?

    public init(address: EDSSettingAddress, value: EDSSettingStoredValue?) {
        self.address = address
        self.value = value
    }
}

// MARK: - 存储协议

/// 设置值存储。
///
/// 关键约定：
/// - `readRaw` 返回 `nil` 表示"从未写过"，与"显式存了默认值"必须区分；
/// - `commitBatch` 对 **session 观察者** 一次可见，但**不承诺存储层事务**（UserDefaults 逐 key 通知）；
/// - `remove` 需要地址（含 store 信息）且可失败。
public protocol EDSSettingStore: AnyObject {
    func readRaw(_ address: EDSSettingAddress) throws -> EDSSettingStoredValue?
    func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) throws
    func remove(at address: EDSSettingAddress) throws
    func commitBatch(_ changes: [EDSSettingErasedChange]) throws
}

extension EDSSettingStore {

    /// 泛型读取：不存在的 key 回落到默认值，并标记来源。
    public func read<Value: EDSSettingValue>(_ key: EDSSettingKey<Value>) throws -> EDSSettingRead<Value> {
        let raw = try readRaw(key.address)
        guard let raw else {
            return EDSSettingRead(value: key.defaultValue, source: .defaulted)
        }
        if let value = Value.settingValue(from: raw) {
            return EDSSettingRead(value: value, source: .stored)
        }
        if let coerced = EDSSettingValueRepair.coerce(raw, to: Value.settingKind),
           let value = Value.settingValue(from: coerced) {
            return EDSSettingRead(value: value, source: .repaired)
        }
        return EDSSettingRead(value: key.defaultValue, source: .repaired)
    }

    public func write<Value: EDSSettingValue>(_ value: Value, for key: EDSSettingKey<Value>) throws {
        try writeRaw(value.settingStoredValue, to: key.address)
    }
}

// MARK: - 异步存储

/// 异步后端（文件 / CloudKit / 远程配置）。
///
/// 语义差异（相对同步 store）：
/// - 即时写入是**乐观**的：先更新会话镜像并广播，再异步落盘；失败会回滚镜像并上报；
/// - 暂存提交仍然"成功后才广播"；
/// - 初始化时不会阻塞加载，宿主应在 `.task` 里调用 `await session.reload()`。
public protocol EDSSettingAsyncStore: AnyObject, Sendable {
    func readRaw(_ address: EDSSettingAddress) async throws -> EDSSettingStoredValue?
    func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) async throws
    func remove(at address: EDSSettingAddress) async throws
    func commitBatch(_ changes: [EDSSettingErasedChange]) async throws
}

// MARK: - 错误

public enum EDSSettingError: Error, LocalizedError {
    case readFailed(EDSSettingAddress, underlying: Error)
    case writeFailed(EDSSettingAddress, underlying: Error)
    case conflictUnresolved([EDSSettingConflict])
    case validationFailed([EDSSettingIssue])
    case rollbackFailed(EDSSettingApplyFailure)
    case declarationInvalid([EDSSettingDeclarationIssue])
    case actionCancelled(String)
    case valueTypeMismatch(address: EDSSettingAddress, expected: EDSSettingValueKind, actual: EDSSettingValueKind)
    case unknownAddress(EDSSettingAddress)
    case unknownItem(String)
    case actionInProgress(String)
    case actionRequiresPresenter(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let address, let error):
            return "读取 \(address.itemDebugDescription) 失败：\(error.localizedDescription)"
        case .writeFailed(let address, let error):
            return "写入 \(address.itemDebugDescription) 失败：\(error.localizedDescription)"
        case .conflictUnresolved(let conflicts):
            return "有 \(conflicts.count) 项设置被外部修改，请先处理冲突"
        case .validationFailed(let issues):
            return "校验未通过：\(issues.map(\.id).joined(separator: ", "))"
        case .rollbackFailed(let failure):
            return "回滚失败：\(failure.error.localizedDescription)"
        case .declarationInvalid(let issues):
            return "声明非法：\(issues.map { "\($0.code) \($0.message)" }.joined(separator: "; "))"
        case .actionCancelled(let id):
            return "动作已取消：\(id)"
        case .valueTypeMismatch(let address, let expected, let actual):
            return "\(address.itemDebugDescription) 期望 \(expected.rawValue)，实际 \(actual.rawValue)"
        case .unknownAddress(let address):
            return "未声明的地址：\(address.itemDebugDescription)"
        case .unknownItem(let id):
            return "未声明的设置项：\(id)"
        case .actionInProgress(let id):
            return "动作正在执行：\(id)"
        case .actionRequiresPresenter(let id):
            return "动作需要确认，但未提供确认回调：\(id)"
        case .unsupported(let message):
            return message
        }
    }
}
