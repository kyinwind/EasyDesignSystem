//
//  EDSSettingValidation.swift
//  EDSSettingKit
//
//  §19 声明期校验。
//  用途：在草稿归属、冲突检测之前，先把"一行对应一个地址"这类前提钉死。
//

import Foundation

public struct EDSSettingDeclarationIssue: Error, Hashable, Identifiable, Sendable {
    public enum Severity: String, Hashable, Sendable {
        case error
        /// 不阻断加载，但会在 Debug 日志里提示（例如跨暂存边界引用条件）。
        case warning
    }

    public let id: String
    public let code: String
    public let itemID: String?
    public let sectionID: String?
    public let message: String
    public let severity: Severity

    public init(
        code: String,
        itemID: String? = nil,
        sectionID: String? = nil,
        message: String,
        severity: Severity = .error
    ) {
        self.id = "\(code)-\(itemID ?? sectionID ?? "-")"
        self.code = code
        self.itemID = itemID
        self.sectionID = sectionID
        self.message = message
        self.severity = severity
    }
}

extension EDSSettingPage {

    /// 纯函数、无副作用。DEBUG 下由入口自动调用并 fail-fast。
    public func validate() -> [EDSSettingDeclarationIssue] {
        var issues: [EDSSettingDeclarationIssue] = []

        // D10 页面 id
        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(code: "D10", sectionID: nil, message: "page.id 不能为空"))
        }

        // D1 行 id 唯一
        var seenItemIDs: Set<String> = []
        // D2 地址唯一
        var seenAddresses: [EDSSettingAddress: String] = [:]
        // D9 computed id 唯一
        var seenComputedIDs: [String: String] = [:]
        // D7 动作 id 唯一
        var seenActionIDs: Set<String> = []
        // D5 暂存作用域混用
        var hasPageScopedStaged = false
        var hasSectionScopedStaged = false
        // D6 地址跨边界（由 D2 保证，这里仅记录边界归属用于诊断）
        var addressTargets: [EDSSettingAddress: Set<EDSSettingCommitTargetKey>] = [:]
        // D8 条件引用检查
        var declaredByAddress: [EDSSettingAddress: (item: EDSSettingItem, sectionID: String, target: EDSCommitTarget?)] = [:]

        for section in sections {
            if section.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(code: "D10", sectionID: section.id, message: "section.id 不能为空"))
            }

            let target = commitTarget(forSectionID: section.id)
            switch target {
            case .section:
                hasSectionScopedStaged = true
            case .page:
                hasPageScopedStaged = true
            case nil:
                break
            }

            for item in section.items {
                if seenItemIDs.contains(item.id) {
                    issues.append(.init(code: "D1", itemID: item.id, sectionID: section.id,
                                        message: "item.id 重复：\(item.id)"))
                }
                seenItemIDs.insert(item.id)

                if let address = item.control.address {
                    if let owner = seenAddresses[address] {
                        issues.append(.init(code: "D2", itemID: item.id, sectionID: section.id,
                                            message: "地址 \(address.itemDebugDescription) 已被 \(owner) 声明"))
                    }
                    seenAddresses[address] = item.id
                    declaredByAddress[address] = (item, section.id, target)
                    if let key = target.map(EDSSettingCommitTargetKey.init) {
                        addressTargets[address, default: []].insert(key)
                    }
                }

                // D4 暂存边界内不得出现 computed 源
                if target != nil, item.control.isComputed,
                   let address = item.control.address {
                    issues.append(.init(code: "D4", itemID: item.id, sectionID: section.id,
                                        message: "暂存分组里不能出现 computed 源（\(address.itemDebugDescription)）；请移到即时分组，或用自定义 store 接入"))
                }

                // D9 computed id
                if let computedID = item.control.address?.computedID {
                    if computedID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        issues.append(.init(code: "D9", itemID: item.id, sectionID: section.id,
                                            message: "computed.id 不能为空"))
                    } else if let owner = seenComputedIDs[computedID], owner != item.id {
                        issues.append(.init(code: "D9", itemID: item.id, sectionID: section.id,
                                            message: "computed.id 重复：\(computedID)"))
                    }
                    seenComputedIDs[computedID] = item.id
                }

                // D7 动作 id
                if case .action = item.control {
                    if seenActionIDs.contains(item.id) {
                        issues.append(.init(code: "D7", itemID: item.id, sectionID: section.id,
                                            message: "action id 重复：\(item.id)"))
                    }
                    seenActionIDs.insert(item.id)
                }
            }
        }

        // D5 page-scope 与 section-scope 不得同时存在
        if hasPageScopedStaged && hasSectionScopedStaged {
            issues.append(.init(code: "D5", sectionID: nil,
                                message: "同一页不能同时使用 page 级与 section 级暂存边界"))
        }

        // D8 条件引用：必须同页声明（D8a）、同 store（D8b）；跨暂存边界允许但给 warning（D8c）
        for section in sections {
            for item in section.items {
                guard let visibility = item.visibility else { continue }
                let itemStore = item.control.address?.storeID
                for reference in visibility.condition.referencedAddresses {
                    guard let declared = declaredByAddress[reference] else {
                        issues.append(.init(
                            code: "D8a",
                            itemID: item.id,
                            sectionID: section.id,
                            message: "条件引用了未声明的 key：\(reference.itemDebugDescription)"
                        ))
                        continue
                    }

                    if let itemStore, let referenceStore = reference.storeID, itemStore != referenceStore {
                        issues.append(.init(
                            code: "D8b",
                            itemID: item.id,
                            sectionID: section.id,
                            message: "条件引用的 key 与本项不在同一 store：\(reference.itemDebugDescription)"
                        ))
                    }

                    let itemTarget = commitTarget(forSectionID: section.id)
                    if let itemTarget, let referenceTarget = declared.target, referenceTarget != itemTarget {
                        issues.append(.init(
                            code: "D8c",
                            itemID: item.id,
                            sectionID: section.id,
                            message: "条件引用了另一个暂存边界的 key（\(reference.itemDebugDescription)），求值时用的是已提交值",
                            severity: .warning
                        ))
                    }
                }
            }
        }

        // D6 同一地址跨两个提交边界
        for (address, targets) in addressTargets where targets.count > 1 {
            issues.append(.init(code: "D6", sectionID: nil,
                                message: "地址 \(address.itemDebugDescription) 出现在多个提交边界"))
        }

        return issues
    }
}

/// 提交目标的哈希包装（`EDSCommitTarget` 里的 section id 已足够，这里只用于集合计数）。
private struct EDSSettingCommitTargetKey: Hashable {
    let target: EDSCommitTarget

    init(_ target: EDSCommitTarget) {
        self.target = target
    }
}
