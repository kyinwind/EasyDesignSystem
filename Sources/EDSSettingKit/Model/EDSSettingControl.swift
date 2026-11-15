//
//  EDSSettingControl.swift
//  EDSSettingKit
//
//  控件声明与动作。
//

import Foundation

// MARK: - 动作

/// 确认弹窗。危险操作必须提供。
public struct EDSSettingConfirmation: Equatable {
    public let title: EDSSettingText
    public let message: EDSSettingText?
    public let confirmTitle: EDSSettingText
    public let isDestructive: Bool

    public init(
        title: EDSSettingText,
        message: EDSSettingText? = nil,
        confirmTitle: EDSSettingText,
        isDestructive: Bool = false
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.isDestructive = isDestructive
    }
}

/// 进度回调：`nil` 表示不确定进度（转圈）。
/// 进度回调。主 actor 隔离：动作内部若在后台执行，`await MainActor.run { progress(...) }` 即可。
public typealias EDSSettingProgressHandler = @MainActor (Double?) -> Void

/// 设置项动作。
///
/// 三阶段：`prepare`（可选的准备，如扫描）→ 确认弹窗 → `run(progress)`。
/// 这正是历史清理"扫描 → 展示统计并确认 → 删除"的形状；只要静态确认时把 `prepare` 留空。
public struct EDSSettingAction {
    public let confirmation: EDSSettingConfirmation?
    public let prepare: (@MainActor () async throws -> EDSSettingConfirmation?)?
    public let run: (EDSSettingProgressHandler) async throws -> Void
    /// 页面离开时是否取消。默认 false：历史清理这类应跑完。
    public let cancelsOnDisappear: Bool

    public init(
        confirmation: EDSSettingConfirmation? = nil,
        prepare: (@MainActor () async throws -> EDSSettingConfirmation?)? = nil,
        cancelsOnDisappear: Bool = false,
        run: @escaping (EDSSettingProgressHandler) async throws -> Void
    ) {
        self.confirmation = confirmation
        self.prepare = prepare
        self.cancelsOnDisappear = cancelsOnDisappear
        self.run = run
    }
}

// MARK: - 控件

/// 行的控件类型。
///
/// 每个 case 携带**具体**泛型值源（`EDSSettingSource<Bool>` 等），因此类型安全保留在声明处：
/// `.toggle` 不可能配一个 `String` 源。
public enum EDSSettingControl {
    case toggle(EDSSettingSource<Bool>)
    case choice(EDSSettingSource<String>, style: EDSChoiceStyle, options: [EDSSettingOption])
    case number(EDSSettingSource<Double>, range: ClosedRange<Double>, step: Double, style: EDSNumberStyle)
    case integer(EDSSettingSource<Int>, range: ClosedRange<Int>, step: Int)
    case text(EDSSettingSource<String>, placeholder: EDSSettingText?, kind: EDSTextKind)
    case readOnly(EDSSettingText)
    case action(EDSSettingAction)
    case custom(id: String)

    /// 该控件绑定的值地址；只读 / 动作 / 自定义行没有值源。
    public var address: EDSSettingAddress? {
        switch self {
        case .toggle(let source): return source.address
        case .choice(let source, _, _): return source.address
        case .number(let source, _, _, _): return source.address
        case .integer(let source, _, _): return source.address
        case .text(let source, _, _): return source.address
        case .readOnly, .action, .custom: return nil
        }
    }

    /// 该控件绑定的值种类；无值源时为 nil。
    public var kind: EDSSettingValueKind? {
        switch self {
        case .toggle: return .bool
        case .choice, .text: return .string
        case .number: return .double
        case .integer: return .int
        case .readOnly, .action, .custom: return nil
        }
    }

    public var isComputed: Bool {
        switch self {
        case .toggle(let source): return source.isComputed
        case .choice(let source, _, _): return source.isComputed
        case .number(let source, _, _, _): return source.isComputed
        case .integer(let source, _, _): return source.isComputed
        case .text(let source, _, _): return source.isComputed
        case .readOnly, .action, .custom: return false
        }
    }

    /// 会话内部使用：擦除后的值源。
    var erasedSource: EDSSettingErasedSource? {
        switch self {
        case .toggle(let source): return source.erased
        case .choice(let source, _, _): return source.erased
        case .number(let source, _, _, _): return source.erased
        case .integer(let source, _, _): return source.erased
        case .text(let source, _, _): return source.erased
        case .readOnly, .action, .custom: return nil
        }
    }
}

