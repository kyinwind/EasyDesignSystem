//
//  EDSSettingSessionTypes.swift
//  EDSSettingKit
//
//  会话的公开配套类型：变更集、应用结果、冲突、动作状态、热更新策略。
//

import Foundation

// MARK: - 变更

public enum EDSChangeTrigger: Hashable, Sendable {
    case initial
    case immediate(itemID: String)
    case applied(EDSCommitTarget)
    case reverted
}

public struct EDSSettingChange: Hashable, Sendable {
    public let itemID: String
    public let address: EDSSettingAddress
    public let oldValue: EDSSettingStoredValue?
    public let newValue: EDSSettingStoredValue?

    public init(itemID: String, address: EDSSettingAddress,
                oldValue: EDSSettingStoredValue?, newValue: EDSSettingStoredValue?) {
        self.itemID = itemID
        self.address = address
        self.oldValue = oldValue
        self.newValue = newValue
    }
}

public struct EDSSettingChangeSet: Hashable, Sendable {
    public let pageID: String
    public let target: EDSCommitTarget?
    public let trigger: EDSChangeTrigger
    public let changes: [EDSSettingChange]

    public init(pageID: String, target: EDSCommitTarget?, trigger: EDSChangeTrigger,
                changes: [EDSSettingChange]) {
        self.pageID = pageID
        self.target = target
        self.trigger = trigger
        self.changes = changes
    }

    public func contains(address: EDSSettingAddress) -> Bool {
        changes.contains { $0.address == address }
    }

    public func contains(itemID: String) -> Bool {
        changes.contains { $0.itemID == itemID }
    }
}

// MARK: - 补偿

/// 副作用钩子拿到的补偿登记器。
///
/// 在 `onWillChange` 里做了副作用（例如先切主题）就必须 `register` 一个补偿；
/// 写库失败时会话会逆序执行它们。只做无副作用准备时直接忽略即可。
public struct EDSSettingCompensationCollector {
    private let add: (@escaping () -> Void) -> Void
    private let isEnabled: Bool

    init(add: @escaping (@escaping () -> Void) -> Void, isEnabled: Bool = true) {
        self.add = add
        self.isEnabled = isEnabled
    }

    public func register(_ compensation: @escaping () -> Void) {
        guard isEnabled else { return }
        add(compensation)
    }
}

// MARK: - 应用结果

public struct EDSSettingApplyFailure: Sendable {
    public let error: Error
    public let committedStores: [EDSSettingStoreID]
    public let rolledBackStores: [EDSSettingStoreID]
    public let needsReconciliation: Bool

    public init(error: Error,
                committedStores: [EDSSettingStoreID],
                rolledBackStores: [EDSSettingStoreID],
                needsReconciliation: Bool) {
        self.error = error
        self.committedStores = committedStores
        self.rolledBackStores = rolledBackStores
        self.needsReconciliation = needsReconciliation
    }
}

public enum EDSSettingApplyResult {
    case success(EDSSettingChangeSet)
    case failure(EDSSettingApplyFailure)
}

/// 回滚失败后的可查询状态。**不假装一致**。
public struct EDSReconciliation: Hashable {
    public let failedAddresses: [EDSSettingAddress]
    public let message: String

    public init(failedAddresses: [EDSSettingAddress], message: String) {
        self.failedAddresses = failedAddresses
        self.message = message
    }
}

// MARK: - 冲突

public struct EDSSettingConflict: Identifiable, Hashable, Sendable {
    public let itemID: String
    public let address: EDSSettingAddress
    public let baseline: EDSSettingStoredValue?
    public let current: EDSSettingStoredValue?

    public var id: String { itemID }

    public init(itemID: String, address: EDSSettingAddress,
                baseline: EDSSettingStoredValue?, current: EDSSettingStoredValue?) {
        self.itemID = itemID
        self.address = address
        self.baseline = baseline
        self.current = current
    }
}

public enum EDSConflictResolution {
    /// 保留草稿，baseline 更新为当前值（下次 Apply 覆盖外部修改）。
    case keepDraft
    /// 丢弃该项草稿，载入最新值。
    case loadLatest
}

// MARK: - 动作状态

public enum EDSAsyncState: Equatable {
    case idle
    case preparing
    case awaitingConfirmation(EDSSettingConfirmation)
    case running(progress: Double?)
    case succeeded
    case failed(message: String)
    case cancelled

    public var isBusy: Bool {
        switch self {
        case .preparing, .awaitingConfirmation, .running: return true
        default: return false
        }
    }
}

// MARK: - 声明热更新

public enum EDSSettingPageUpdatePolicy {
    /// 只允许文案 / 图标 / 选项 / 校验器变化；结构不同则抛错。草稿与动作状态全部保留。
    case displayOnly
    /// 允许结构变化：保留存活行的草稿，丢弃消失行的草稿；脏边界或运行中动作被删则抛错。
    case structural
}
