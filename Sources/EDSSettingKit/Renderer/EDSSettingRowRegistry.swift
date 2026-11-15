//
//  EDSSettingRowRegistry.swift
//  EDSSettingKit
//
//  自定义行注册表：声明里只存 id，视图由宿主按 id 提供。
//  声明模型里不放 AnyView —— 否则声明不可缓存、不可比较、不可测试。
//

import SwiftUI

/// 页面级注册表。作用域刻意不做全局单例：避免跨页面污染与测试互相干扰。
@MainActor
public struct EDSSettingRowRegistry {
    public typealias Builder = (EDSSettingItem, EDSSettingSession) -> AnyView

    private var builders: [String: Builder]

    public init() {
        self.builders = [:]
    }

    /// 注册一个自定义行。同一 id 重复注册时以最后一次为准（便于宿主按条件覆盖）。
    public mutating func register<Content: View>(
        id: String,
        @ViewBuilder _ content: @escaping (EDSSettingItem, EDSSettingSession) -> Content
    ) {
        builders[id] = { item, session in
            AnyView(content(item, session))
        }
    }

    /// 解析自定义行；未注册返回 nil（渲染层据此给诊断占位）。
    public func view(for item: EDSSettingItem, session: EDSSettingSession) -> AnyView? {
        guard case .custom(let id) = item.control else { return nil }
        return builders[id]?(item, session)
    }

    public func contains(id: String) -> Bool {
        builders[id] != nil
    }

    public var isEmpty: Bool {
        builders.isEmpty
    }
}
