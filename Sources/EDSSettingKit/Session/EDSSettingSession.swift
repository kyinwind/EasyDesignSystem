//
//  EDSSettingSession.swift
//  EDSSettingKit
//
//  运行层：草稿、校验门控、提交管线、冲突检测、动作状态。
//
//  写入管线（§6.7 的顺序契约）：
//    校验 → onWillChange(补偿登记) → 写存储 → 更新已提交镜像 → onChange → onDidApply
//  失败时：逆序补偿 → 回滚已写域 → 重读镜像 → onDidApply(.failure)，且不触发 onChange。
//

import Foundation
import Observation

@MainActor
@Observable
public final class EDSSettingSession {

    // MARK: 公开状态

    public private(set) var page: EDSSettingPage
    /// 同步存储。会话由 async store 构建时为 nil。
    public private(set) var store: (any EDSSettingStore)?
    /// 异步存储。会话由 sync store 构建时为 nil。
    public private(set) var asyncStore: (any EDSSettingAsyncStore)?
    /// 是否异步存储（渲染层据此切换"乐观写入"与提交加载态）。
    public var isAsyncStore: Bool { asyncStore != nil }
    /// 异步提交进行中（渲染层据此禁用提交按钮）。
    public private(set) var isApplying = false

    /// 声明期校验问题（§19）。非空时入口应 fail-fast（DEBUG）或渲染诊断页（RELEASE）。
    public private(set) var declarationIssues: [EDSSettingDeclarationIssue] = []

    /// 写入前钩子。允许副作用，但**必须注册补偿**；无副作用准备直接忽略登记器。
    public var onWillChange: ((EDSSettingChangeSet, EDSSettingCompensationCollector) throws -> Void)?
    /// 写入成功后的唯一一次广播。
    public var onChange: ((EDSSettingChangeSet) -> Void)?
    /// 结果事件（成功 / 失败）。
    public var onDidApply: ((EDSSettingApplyResult) -> Void)?
    /// 动作确认回调。渲染层注入；未注入时有确认需求的动作会失败而不是静默执行。
    public var confirmHandler: (@MainActor (EDSSettingConfirmation) async -> Bool)?

    /// 回滚失败后的可查询状态。
    public private(set) var reconciliation: EDSReconciliation?
    /// 最近一次提交失败（渲染层用来显示页面级错误条；成功时清空）。
    public private(set) var lastFailure: EDSSettingApplyFailure?
    /// 迁移失败（缺步骤 / 迁移闭包抛错）。非 nil 时声明版本不会前进。
    public private(set) var migrationFailure: Error?

    // MARK: 内部状态

    private struct Entry {
        let itemID: String
        let sectionID: String
        let address: EDSSettingAddress
        let kind: EDSSettingValueKind
        let source: EDSSettingErasedSource
        let target: EDSCommitTarget?
    }

    private struct Baseline: Equatable {
        let existed: Bool
        let value: EDSSettingStoredValue?
    }

    private var entries: [Entry] = []
    private var entriesByAddress: [EDSSettingAddress: Entry] = [:]
    private var entriesByItemID: [String: Entry] = [:]
    private var itemsByID: [String: EDSSettingItem] = [:]

    private var committed: [EDSSettingAddress: EDSSettingStoredValue] = [:]
    private var loadErrors: [EDSSettingAddress: Error] = [:]
    private var drafts: [EDSCommitTarget: [EDSSettingAddress: EDSSettingStoredValue]] = [:]
    private var baselines: [EDSSettingAddress: Baseline] = [:]
    private var conflicts: [EDSSettingAddress: EDSSettingConflict] = [:]
    private var actionStates: [String: EDSAsyncState] = [:]
    private var actionTasks: [String: Task<Void, Never>] = [:]

    // MARK: 初始化

    public init(
        page: EDSSettingPage,
        store: any EDSSettingStore = EDSUserDefaultsStore(),
        onChange: ((EDSSettingChangeSet) -> Void)? = nil
    ) {
        self.page = page
        self.store = store
        self.asyncStore = nil
        self.onChange = onChange
        self.declarationIssues = page.validate()
        rebuildEntries()
        runMigrationsSync()
        reloadCommitted()
        #if DEBUG
        let errors = declarationIssues.filter { $0.severity == .error }
        assert(errors.isEmpty, "设置页声明非法：\(errors.map { "\($0.code) \($0.message)" })")
        for warning in declarationIssues where warning.severity == .warning {
            print("[EDSSettingKit] 声明警告 \(warning.code)：\(warning.message)")
        }
        #endif
    }

    /// 声明热更新（语言切换、权限变化后重建声明）。
    public func update(page newPage: EDSSettingPage, policy: EDSSettingPageUpdatePolicy) throws {
        let newIssues = newPage.validate()
        let newEntries = Self.makeEntries(page: newPage)

        switch policy {
        case .displayOnly:
            let oldShape = entries.map { "\($0.itemID)|\($0.address.itemDebugDescription)|\($0.kind.rawValue)|\($0.target?.debugKey ?? "immediate")" }
            let newShape = newEntries.map { "\($0.itemID)|\($0.address.itemDebugDescription)|\($0.kind.rawValue)|\($0.target?.debugKey ?? "immediate")" }
            guard Set(oldShape) == Set(newShape) else {
                throw EDSSettingError.unsupported("displayOnly 更新不允许改变结构；请改用 .structural")
            }
        case .structural:
            let newItemIDs = Set(newEntries.map(\.itemID))
            let removed = entries.filter { !newItemIDs.contains($0.itemID) }
            for entry in removed {
                if actionStates[entry.itemID]?.isBusy == true {
                    throw EDSSettingError.unsupported("结构更新会删除正在执行的动作：\(entry.itemID)")
                }
                if let target = entry.target, drafts[target]?[entry.address] != nil {
                    throw EDSSettingError.unsupported("结构更新会删除未提交的草稿：\(entry.itemID)")
                }
            }
            for (target, values) in drafts {
                let surviving = values.filter { newItemIDs.contains(entriesByAddress[$0.key]?.itemID ?? "") }
                drafts[target] = surviving.isEmpty ? nil : surviving
            }
        }

        page = newPage
        declarationIssues = newIssues
        rebuildEntries()
        reloadCommitted()
        refreshAllConflicts()
    }

    // MARK: 读取

    public func value<Value: EDSSettingValue>(for key: EDSSettingKey<Value>) throws -> Value {
        try value(for: .stored(key))
    }

    public func value<Value: EDSSettingValue>(for source: EDSSettingSource<Value>) throws -> Value {
        let address = source.address
        guard entriesByAddress[address] != nil else {
            throw EDSSettingError.unknownAddress(address)
        }
        if let error = loadErrors[address] {
            throw EDSSettingError.readFailed(address, underlying: error)
        }
        if let stored = draftValue(address) ?? committed[address] {
            if let value = Value.settingValue(from: stored) {
                return value
            }
            if let coerced = EDSSettingValueRepair.coerce(stored, to: Value.settingKind),
               let value = Value.settingValue(from: coerced) {
                return value
            }
        }
        switch source {
        case .stored(let key):
            return key.defaultValue
        case .computed(let computed):
            guard let fallback = computed.defaultValue else {
                throw EDSSettingError.readFailed(address, underlying: EDSSettingError.unsupported("computed 源没有默认值"))
            }
            return fallback
        }
    }

    /// 某行当前的擦除值（草稿优先）。
    public func storedValue(for itemID: String) -> EDSSettingStoredValue? {
        guard let entry = entriesByItemID[itemID] else { return nil }
        return draftValue(entry.address) ?? committed[entry.address]
    }

    /// 读取失败的行 id 集合（渲染层据此显示行内错误态）。
    public var failedItemIDs: Set<String> {
        var result: Set<String> = []
        for (address, _) in loadErrors {
            if let entry = entriesByAddress[address] { result.insert(entry.itemID) }
        }
        return result
    }

    // MARK: 写入

    public func set<Value: EDSSettingValue>(_ value: Value, for source: EDSSettingSource<Value>) throws {
        try setSync(value, for: source)
    }

    private func setSync<Value: EDSSettingValue>(_ value: Value, for source: EDSSettingSource<Value>) throws {
        let address = source.address
        guard let entry = entriesByAddress[address] else {
            throw EDSSettingError.unknownAddress(address)
        }
        let stored = value.settingStoredValue

        if let target = entry.target, !entry.source.isComputed {
            drafts[target, default: [:]][address] = stored
            if baselines[address] == nil {
                let current = committed[address]
                baselines[address] = Baseline(existed: current != nil, value: current)
            }
            return
        }

        try commit(
            changes: [EDSSettingErasedChange(address: address, value: stored)],
            target: nil,
            trigger: .immediate(itemID: entry.itemID)
        )
    }

    public func apply(_ target: EDSCommitTarget) throws {
        try applySync(target)
    }

    private func applySync(_ target: EDSCommitTarget) throws {
        guard let draft = drafts[target], !draft.isEmpty else { return }

        try refreshConflicts(for: target)
        let pending = draft.keys.compactMap { conflicts[$0] }
        guard pending.isEmpty else {
            throw EDSSettingError.conflictUnresolved(pending)
        }

        let blocking = issues(for: target).filter { $0.severity == .blocking }
        guard blocking.isEmpty else {
            throw EDSSettingError.validationFailed(blocking)
        }

        let changes = draft.map { EDSSettingErasedChange(address: $0.key, value: $0.value) }
        try commit(changes: changes, target: target, trigger: .applied(target))
    }

    /// 丢弃所有未提交草稿（离开页面时用）。冲突与 baseline 一并清理。
    public func discardAllDrafts() {
        drafts.removeAll()
        baselines.removeAll()
        conflicts.removeAll()
    }

    public func revert(_ target: EDSCommitTarget) {
        guard let draft = drafts[target] else { return }
        for address in draft.keys {
            baselines.removeValue(forKey: address)
            conflicts.removeValue(forKey: address)
        }
        drafts.removeValue(forKey: target)
    }

    public func resetToDefaults(_ target: EDSCommitTarget) throws {
        for entry in entries where entry.target == target {
            if let defaultValue = entry.source.storedDefault {
                drafts[target, default: [:]][entry.address] = defaultValue
                if baselines[entry.address] == nil {
                    let current = committed[entry.address]
                    baselines[entry.address] = Baseline(existed: current != nil, value: current)
                }
            } else if case .computed(_, _, _, _, let reset) = entry.source, let reset {
                try reset()
            }
        }
        try refreshConflicts(for: target)
    }

    // MARK: 刷新与冲突

    public func reload() throws {
        try reloadSync()
    }

    private func reloadSync() throws {
        var firstError: Error?
        for entry in entries {
            do {
                let raw = try readSource(entry)
                if let raw {
                    committed[entry.address] = raw
                } else {
                    committed.removeValue(forKey: entry.address)
                }
                loadErrors.removeValue(forKey: entry.address)
            } catch {
                loadErrors[entry.address] = error
                if firstError == nil { firstError = error }
            }
        }
        refreshAllConflicts()
        if let firstError { throw firstError }
    }

    public func conflicts(for target: EDSCommitTarget) -> [EDSSettingConflict] {
        guard let draft = drafts[target] else { return [] }
        let addresses = Set(draft.keys)
        return conflicts.values.filter { addresses.contains($0.address) }.sorted { $0.itemID < $1.itemID }
    }

    public func resolveConflict(itemID: String, with resolution: EDSConflictResolution) throws {
        guard let entry = entriesByItemID[itemID], let target = entry.target else {
            throw EDSSettingError.unknownItem(itemID)
        }
        switch resolution {
        case .keepDraft:
            let current = committed[entry.address]
            baselines[entry.address] = Baseline(existed: current != nil, value: current)
            conflicts.removeValue(forKey: entry.address)
        case .loadLatest:
            drafts[target]?.removeValue(forKey: entry.address)
            if drafts[target]?.isEmpty == true { drafts.removeValue(forKey: target) }
            baselines.removeValue(forKey: entry.address)
            conflicts.removeValue(forKey: entry.address)
        }
    }

    private func refreshConflicts(for target: EDSCommitTarget) throws {
        guard let draft = drafts[target] else { return }
        for address in draft.keys {
            if let baseline = baselines[address] {
                let current = try readCurrent(address)
                let same = baseline.existed == (current != nil) && baseline.value == current
                if !same {
                    conflicts[address] = EDSSettingConflict(
                        itemID: entriesByAddress[address]?.itemID ?? address.itemDebugDescription,
                        address: address,
                        baseline: baseline.value,
                        current: current
                    )
                } else {
                    conflicts.removeValue(forKey: address)
                }
            }
        }
    }

    private func refreshAllConflicts() {
        for target in drafts.keys {
            try? refreshConflicts(for: target)
        }
    }

    private func readCurrent(_ address: EDSSettingAddress) throws -> EDSSettingStoredValue? {
        guard let entry = entriesByAddress[address] else { return nil }
        return try readSource(entry)
    }

    // MARK: 校验

    /// 该行当前是否可见（条件显隐）。未知 id 按可见处理。
    public func isVisible(itemID: String) -> Bool {
        guard let item = itemsByID[itemID] else { return true }
        return resolve(item).visible
    }

    /// 该行当前是否可用（`disabled` / `enabled` 效果）。未知 id 按可用处理。
    public func isEnabled(itemID: String) -> Bool {
        guard let item = itemsByID[itemID] else { return true }
        return resolve(item).enabled
    }

    private func resolve(_ item: EDSSettingItem) -> (visible: Bool, enabled: Bool) {
        guard let visibility = item.visibility else { return (true, true) }
        let satisfied = visibility.condition.isSatisfied { [weak self] address in
            self?.currentValue(address)
        }
        switch visibility.effect {
        case .hidden:
            return (!satisfied, true)
        case .shown:
            return (satisfied, true)
        case .disabled:
            return (true, !satisfied)
        case .enabled:
            return (true, satisfied)
        }
    }

    /// 当前有效值：草稿优先，其次已提交值，最后落到声明里的默认值。
    /// 少了默认值这一层，"从未写过"的设置会让条件永远不成立。
    private func currentValue(_ address: EDSSettingAddress) -> EDSSettingStoredValue? {
        if let value = draftValue(address) ?? committed[address] { return value }
        return entriesByAddress[address]?.source.storedDefault
    }

    public func issues(for target: EDSCommitTarget) -> [EDSSettingIssue] {
        var result: [EDSSettingIssue] = []
        let reading = draftReading(for: target)
        let sections = sections(for: target)
        for section in sections {
            if let validator = section.validator {
                result.append(contentsOf: validator.validate(reading))
            }
        }
        if let validator = page.validator {
            result.append(contentsOf: validator.validate(reading))
        }
        return result
    }

    public var dirtyTargets: Set<EDSCommitTarget> {
        var result: Set<EDSCommitTarget> = []
        for (target, values) in drafts {
            for (address, value) in values where committed[address] != value {
                result.insert(target)
                break
            }
        }
        return result
    }

    public func isDirty(_ target: EDSCommitTarget) -> Bool {
        dirtyTargets.contains(target)
    }

    // MARK: 动作

    @discardableResult
    public func performAction(id: String, _ action: EDSSettingAction) -> Task<Void, Never> {
        if let state = actionStates[id], state.isBusy {
            return Task {}
        }
        // 同步置位，避免两次连续调用都通过 isBusy 检查。
        actionStates[id] = .preparing
        let task = Task { [weak self] in
            guard let self else { return }
            await self.runAction(id: id, action: action)
        }
        actionTasks[id] = task
        return task
    }

    public func cancelAction(id: String) {
        actionTasks[id]?.cancel()
    }

    public func cancelAllActions() {
        for task in actionTasks.values { task.cancel() }
        actionTasks.removeAll()
    }

    public func clearFailure() {
        lastFailure = nil
    }

    public func actionState(for id: String) -> EDSAsyncState {
        actionStates[id] ?? .idle
    }

    private func runAction(id: String, action: EDSSettingAction) async {
        actionStates[id] = .preparing
        do {
            var confirmation: EDSSettingConfirmation?
            if let prepare = action.prepare {
                confirmation = try await prepare()
            }
            if confirmation == nil {
                confirmation = action.confirmation
            }
            if let confirmation {
                actionStates[id] = .awaitingConfirmation(confirmation)
                guard let confirmHandler else {
                    throw EDSSettingError.actionRequiresPresenter(id)
                }
                let approved = await confirmHandler(confirmation)
                guard approved else {
                    actionStates[id] = .cancelled
                    actionTasks.removeValue(forKey: id)
                    return
                }
            }
            try Task.checkCancellation()
            actionStates[id] = .running(progress: nil)
            try await action.run { [weak self] progress in
                guard let self else { return }
                self.actionStates[id] = .running(progress: progress)
            }
            actionStates[id] = .succeeded
        } catch is CancellationError {
            actionStates[id] = .cancelled
        } catch {
            actionStates[id] = .failed(message: error.localizedDescription)
        }
        actionTasks.removeValue(forKey: id)
    }

    // MARK: 提交管线

    private func commit(
        changes: [EDSSettingErasedChange],
        target: EDSCommitTarget?,
        trigger: EDSChangeTrigger
    ) throws {
        guard !changes.isEmpty else { return }

        let resolved = changes.map { change in
            EDSSettingChange(
                itemID: entriesByAddress[change.address]?.itemID ?? change.address.itemDebugDescription,
                address: change.address,
                oldValue: committed[change.address],
                newValue: change.value
            )
        }
        let changeSet = EDSSettingChangeSet(pageID: page.id, target: target, trigger: trigger, changes: resolved)

        var compensations: [() -> Void] = []
        let collector = EDSSettingCompensationCollector(add: { compensations.append($0) })
        var written: [EDSSettingChange] = []

        do {
            try onWillChange?(changeSet, collector)
            try write(changes, written: &written)
        } catch {
            for compensation in compensations.reversed() { compensation() }
            let failure = rollback(written: written, cause: error)
            reloadCommitted()
            lastFailure = failure
            onDidApply?(.failure(failure))
            throw error
        }

        for change in changes {
            if let value = change.value {
                committed[change.address] = value
            } else {
                committed.removeValue(forKey: change.address)
            }
        }
        if let target {
            for change in changes {
                baselines.removeValue(forKey: change.address)
                conflicts.removeValue(forKey: change.address)
            }
            drafts.removeValue(forKey: target)
        }

        lastFailure = nil
        onChange?(changeSet)
        onDidApply?(.success(changeSet))
    }

    private func write(_ changes: [EDSSettingErasedChange], written: inout [EDSSettingChange]) throws {
        var storedByStore: [EDSSettingStoreID: [EDSSettingErasedChange]] = [:]
        var computed: [EDSSettingErasedChange] = []

        for change in changes {
            switch change.address {
            case .stored(let store, _):
                storedByStore[store, default: []].append(change)
            case .computed:
                computed.append(change)
            }
        }

        for (_, group) in storedByStore {
            // 先登记"尝试过"，再写入：批量写可能中途失败，回滚必须覆盖已写与半写的 key。
            written.append(contentsOf: group.map(record(of:)))
            try requireStore().commitBatch(group)
        }

        for change in computed {
            guard let entry = entriesByAddress[change.address],
                  case .computed(_, _, _, let writeValue, _) = entry.source else {
                continue
            }
            written.append(record(of: change))
            if let value = change.value {
                try writeValue(value)
            }
        }
    }

    private func record(of change: EDSSettingErasedChange) -> EDSSettingChange {
        EDSSettingChange(
            itemID: entriesByAddress[change.address]?.itemID ?? change.address.itemDebugDescription,
            address: change.address,
            oldValue: committed[change.address],
            newValue: change.value
        )
    }

    private func rollback(written: [EDSSettingChange], cause: Error) -> EDSSettingApplyFailure {
        var committedStores: [EDSSettingStoreID] = []
        var rolledBackStores: [EDSSettingStoreID] = []
        var failed: [EDSSettingAddress] = []

        for change in written {
            guard let old = change.oldValue else {
                switch change.address {
                case .stored:
                    do { try requireStore().remove(at: change.address) } catch { failed.append(change.address) }
                case .computed:
                    // computed 无法回到"不存在"，只能标记待核对，不假装一致。
                    failed.append(change.address)
                }
                continue
            }
            do {
                switch change.address {
                case .stored(let storeID, _):
                    try requireStore().writeRaw(old, to: change.address)
                    if !committedStores.contains(storeID) { committedStores.append(storeID) }
                    if !rolledBackStores.contains(storeID) { rolledBackStores.append(storeID) }
                case .computed:
                    if let entry = entriesByAddress[change.address],
                       case .computed(_, _, _, let writeValue, _) = entry.source {
                        try writeValue(old)
                    }
                }
            } catch {
                failed.append(change.address)
            }
        }

        if !failed.isEmpty {
            reconciliation = EDSReconciliation(
                failedAddresses: failed,
                message: "部分设置已生效但回滚失败，请核对后重试"
            )
        }

        return EDSSettingApplyFailure(
            error: cause,
            committedStores: committedStores,
            rolledBackStores: rolledBackStores,
            needsReconciliation: !failed.isEmpty
        )
    }

    // MARK: 内部工具

    private func requireStore() throws -> any EDSSettingStore {
        guard let store else {
            throw EDSSettingError.unsupported("该会话使用异步存储，请调用 async 版本")
        }
        return store
    }

    /// 生成诊断快照（纯数据，视图只是它的渲染）。
    public func diagnostics() -> EDSSettingDiagnosticsSnapshot {
        let rows = page.allItems.map { item -> EDSSettingDiagnosticRow in
            let address = item.control.address
            let dirty: Bool = {
                guard let address, let target = entriesByAddress[address]?.target else { return false }
                return dirtyTargets.contains(target)
            }()
            return EDSSettingDiagnosticRow(
                id: item.id,
                address: address?.itemDebugDescription,
                value: storedValue(for: item.id)?.debugDescription,
                isDirty: dirty,
                isVisible: isVisible(itemID: item.id),
                isEnabled: isEnabled(itemID: item.id),
                readError: address.flatMap { loadErrors[$0] }?.localizedDescription,
                conflict: address.flatMap { conflicts[$0] }.map {
                    "baseline=\($0.baseline?.debugDescription ?? "nil") current=\($0.current?.debugDescription ?? "nil")"
                }
            )
        }

        return EDSSettingDiagnosticsSnapshot(
            pageID: page.id,
            schemaVersion: page.schemaVersion,
            declarationIssues: declarationIssues,
            rows: rows,
            reconciliation: reconciliation,
            lastFailure: lastFailure?.error.localizedDescription,
            migrationFailure: migrationFailure?.localizedDescription
        )
    }

    private func runMigrationsSync() {
        guard let store else { return }
        do {
            var installed = try store.readRaw(EDSSettingSchema.versionAddress(for: page.id))?.intValue
                ?? EDSSettingSchema.baselineVersion
            let target = page.schemaVersion
            // 基线版本不写任何东西：避免在宿主存储里留下无意义的元数据。
            guard installed < target else { return }
            var steps = 0
            while installed < target {
                guard let migration = page.migrations.first(where: { $0.from == installed }) else {
                    throw EDSSettingMigrationError.missingStep(from: installed, to: target)
                }
                try migration.run()
                installed = migration.to
                steps += 1
                if steps > 100 { throw EDSSettingMigrationError.tooManySteps }
            }
            try store.writeRaw(.int(target), to: EDSSettingSchema.versionAddress(for: page.id))
        } catch {
            migrationFailure = error
        }
    }

    private func runMigrationsAsync() async {
        guard let asyncStore else { return }
        let address = EDSSettingSchema.versionAddress(for: page.id)
        do {
            var installed = try await asyncStore.readRaw(address)?.intValue
                ?? EDSSettingSchema.baselineVersion
            let target = page.schemaVersion
            guard installed < target else { return }
            var steps = 0
            while installed < target {
                guard let migration = page.migrations.first(where: { $0.from == installed }) else {
                    throw EDSSettingMigrationError.missingStep(from: installed, to: target)
                }
                try migration.run()
                installed = migration.to
                steps += 1
                if steps > 100 { throw EDSSettingMigrationError.tooManySteps }
            }
            try await asyncStore.writeRaw(.int(target), to: address)
        } catch {
            migrationFailure = error
        }
    }

    private func rebuildEntries() {
        entries = Self.makeEntries(page: page)
        entriesByAddress = Dictionary(uniqueKeysWithValues: entries.map { ($0.address, $0) })
        entriesByItemID = Dictionary(uniqueKeysWithValues: entries.map { ($0.itemID, $0) })
        itemsByID = Dictionary(
            uniqueKeysWithValues: page.allItems.map { ($0.id, $0) }
        )
    }

    private static func makeEntries(page: EDSSettingPage) -> [Entry] {
        var result: [Entry] = []
        for section in page.sections {
            let target = page.commitTarget(forSectionID: section.id)
            for item in section.items {
                guard let source = item.control.erasedSource, let kind = item.control.kind else { continue }
                result.append(
                    Entry(
                        itemID: item.id,
                        sectionID: section.id,
                        address: source.address,
                        kind: kind,
                        source: source,
                        target: target
                    )
                )
            }
        }
        return result
    }

    private func reloadCommitted() {
        for entry in entries {
            do {
                let raw = try readSource(entry)
                if let raw {
                    committed[entry.address] = raw
                } else {
                    committed.removeValue(forKey: entry.address)
                }
                loadErrors.removeValue(forKey: entry.address)
            } catch {
                loadErrors[entry.address] = error
            }
        }
    }

    private func readSource(_ entry: Entry) throws -> EDSSettingStoredValue? {
        switch entry.source {
        case .stored(_, _, _):
            return try requireStore().readRaw(entry.address)
        case .computed(_, _, let read, _, _):
            return try read()
        }
    }

    private func draftValue(_ address: EDSSettingAddress) -> EDSSettingStoredValue? {
        guard let target = entriesByAddress[address]?.target else { return nil }
        return drafts[target]?[address]
    }

    private func sections(for target: EDSCommitTarget) -> [EDSSettingSection] {
        switch target {
        case .page:
            return page.sections.filter { page.commitTarget(forSectionID: $0.id) == .page }
        case .section(let id):
            return page.sections.filter { $0.id == id }
        }
    }

    private func draftReading(for target: EDSCommitTarget) -> EDSSettingDraftReading {
        var values: [EDSSettingAddress: EDSSettingStoredValue] = [:]
        for entry in entries where entry.target == target {
            if let draft = drafts[target]?[entry.address] {
                values[entry.address] = draft
            } else if let committed = committed[entry.address] {
                values[entry.address] = committed
            }
        }
        var defaults: [EDSSettingAddress: EDSSettingStoredValue] = [:]
        for entry in entries where entry.target == target {
            if let defaultValue = entry.source.storedDefault {
                defaults[entry.address] = defaultValue
            }
        }
        return EDSSettingDraftReading(
            values: values,
            defaults: defaults,
            visible: { [weak self] itemID in self?.isVisible(itemID: itemID) ?? true },
            enabled: { [weak self] itemID in self?.isEnabled(itemID: itemID) ?? true }
        )
    }

    // MARK: - 异步存储（乐观即时写入 + 异步提交）

    private var pendingWrites: [Task<Void, Never>] = []

    /// 测试用：还有多少乐观写入没落盘。
    var pendingWriteCountForTesting: Int { pendingWrites.count }

    public init(
        page: EDSSettingPage,
        asyncStore: any EDSSettingAsyncStore,
        onChange: ((EDSSettingChangeSet) -> Void)? = nil
    ) {
        self.page = page
        self.store = nil
        self.asyncStore = asyncStore
        self.onChange = onChange
        self.declarationIssues = page.validate()
        rebuildEntries()
        #if DEBUG
        let errors = declarationIssues.filter { $0.severity == .error }
        assert(errors.isEmpty, "设置页声明非法：\(errors.map { "\($0.code) \($0.message)" })")
        for warning in declarationIssues where warning.severity == .warning {
            print("[EDSSettingKit] 声明警告 \(warning.code)：\(warning.message)")
        }
        #endif
        // 不阻塞初始化；迁移与首轮加载都在后台完成。
        Task { @MainActor [weak self] in
            await self?.runMigrationsAsync()
            try? await self?.reload()
        }
    }

    /// 等待所有乐观写入落盘（退出前 / 测试里用）。
    public func flushPendingWrites() async {
        let tasks = pendingWrites
        pendingWrites.removeAll()
        for task in tasks { await task.value }
    }

    /// 异步读过的值会写回镜像；冲突在全部读完后统一刷新。
    public func reload() async throws {
        guard let asyncStore else {
            try reloadSync()
            return
        }
        var firstError: Error?
        for entry in entries {
            do {
                let raw: EDSSettingStoredValue?
                switch entry.source {
                case .stored:
                    raw = try await asyncStore.readRaw(entry.address)
                case .computed(_, _, let read, _, _):
                    raw = try read()
                }
                if let raw {
                    committed[entry.address] = raw
                } else {
                    committed.removeValue(forKey: entry.address)
                }
                loadErrors.removeValue(forKey: entry.address)
            } catch {
                loadErrors[entry.address] = error
                if firstError == nil { firstError = error }
            }
        }
        await refreshAllConflictsAsync()
        if let firstError { throw firstError }
    }

    public func apply(_ target: EDSCommitTarget) async throws {
        guard let asyncStore else {
            try applySync(target)
            return
        }
        guard let draft = drafts[target], !draft.isEmpty else { return }

        try await refreshConflictsAsync(for: target)
        let pending = draft.keys.compactMap { conflicts[$0] }
        guard pending.isEmpty else {
            throw EDSSettingError.conflictUnresolved(pending)
        }
        let blocking = issues(for: target).filter { $0.severity == .blocking }
        guard blocking.isEmpty else {
            throw EDSSettingError.validationFailed(blocking)
        }

        isApplying = true
        defer { isApplying = false }

        let changes = draft.map { EDSSettingErasedChange(address: $0.key, value: $0.value) }
        try await commitAsync(changes: changes, target: target, trigger: .applied(target))
        _ = asyncStore
    }

    /// 即时写入（异步、非乐观）：等待落盘后才广播。
    public func set<Value: EDSSettingValue>(
        _ value: Value,
        for source: EDSSettingSource<Value>
    ) async throws {
        guard asyncStore != nil else {
            try setSync(value, for: source)
            return
        }
        let address = source.address
        guard let entry = entriesByAddress[address] else {
            throw EDSSettingError.unknownAddress(address)
        }
        let stored = value.settingStoredValue

        if let target = entry.target, !entry.source.isComputed {
            drafts[target, default: [:]][address] = stored
            if baselines[address] == nil {
                let current = committed[address]
                baselines[address] = Baseline(existed: current != nil, value: current)
            }
            return
        }

        isApplying = true
        defer { isApplying = false }
        try await commitAsync(
            changes: [EDSSettingErasedChange(address: address, value: stored)],
            target: nil,
            trigger: .immediate(itemID: entry.itemID)
        )
    }

    /// 即时写入（同步入口、乐观）：先更新镜像并广播，再异步落盘；失败回滚并广播 `.reverted`。
    /// 渲染层的控件绑定用这个：SwiftUI 的 Binding 是同步的，不能 await。
    public func setOptimistically<Value: EDSSettingValue>(
        _ value: Value,
        for source: EDSSettingSource<Value>
    ) {
        guard asyncStore != nil else {
            try? setSync(value, for: source)
            return
        }
        let address = source.address
        guard let entry = entriesByAddress[address] else { return }
        let newValue = value.settingStoredValue

        if let target = entry.target, !entry.source.isComputed {
            drafts[target, default: [:]][address] = newValue
            if baselines[address] == nil {
                let current = committed[address]
                baselines[address] = Baseline(existed: current != nil, value: current)
            }
            return
        }

        let oldValue = committed[address]
        let change = EDSSettingChange(
            itemID: entry.itemID,
            address: address,
            oldValue: oldValue,
            newValue: newValue
        )
        let changeSet = EDSSettingChangeSet(
            pageID: page.id,
            target: nil,
            trigger: .immediate(itemID: entry.itemID),
            changes: [change]
        )

        var compensations: [() -> Void] = []
        let collector = EDSSettingCompensationCollector(add: { compensations.append($0) })
        do {
            try onWillChange?(changeSet, collector)
        } catch {
            let failure = EDSSettingApplyFailure(
                error: error,
                committedStores: [],
                rolledBackStores: [],
                needsReconciliation: false
            )
            lastFailure = failure
            onDidApply?(.failure(failure))
            return
        }

        committed[address] = newValue
        onChange?(changeSet)

        let task = Task { @MainActor [weak self] in
            guard let self, let asyncStore = self.asyncStore else { return }
            do {
                try await asyncStore.writeRaw(newValue, to: address)
                self.onDidApply?(.success(changeSet))
            } catch {
                for compensation in compensations.reversed() { compensation() }
                if let oldValue {
                    self.committed[address] = oldValue
                } else {
                    self.committed.removeValue(forKey: address)
                }
                let failure = EDSSettingApplyFailure(
                    error: error,
                    committedStores: [],
                    rolledBackStores: [],
                    needsReconciliation: false
                )
                self.lastFailure = failure
                self.onDidApply?(.failure(failure))
                self.onChange?(
                    EDSSettingChangeSet(
                        pageID: self.page.id,
                        target: nil,
                        trigger: .reverted,
                        changes: [change]
                    )
                )
            }
        }
        pendingWrites.append(task)
    }

    private func commitAsync(
        changes: [EDSSettingErasedChange],
        target: EDSCommitTarget?,
        trigger: EDSChangeTrigger
    ) async throws {
        guard let asyncStore else {
            throw EDSSettingError.unsupported("该会话没有异步存储")
        }
        guard !changes.isEmpty else { return }

        let resolved = changes.map { change in
            EDSSettingChange(
                itemID: entriesByAddress[change.address]?.itemID ?? change.address.itemDebugDescription,
                address: change.address,
                oldValue: committed[change.address],
                newValue: change.value
            )
        }
        let changeSet = EDSSettingChangeSet(pageID: page.id, target: target, trigger: trigger, changes: resolved)

        var compensations: [() -> Void] = []
        let collector = EDSSettingCompensationCollector(add: { compensations.append($0) })
        var written: [EDSSettingChange] = []

        do {
            try onWillChange?(changeSet, collector)
            try await writeAsync(changes, asyncStore: asyncStore, written: &written)
        } catch {
            for compensation in compensations.reversed() { compensation() }
            let failure = await rollbackAsync(written: written, asyncStore: asyncStore, cause: error)
            await reloadCommittedAsync(asyncStore: asyncStore)
            lastFailure = failure
            onDidApply?(.failure(failure))
            throw error
        }

        for change in changes {
            if let value = change.value {
                committed[change.address] = value
            } else {
                committed.removeValue(forKey: change.address)
            }
        }
        if let target {
            for change in changes {
                baselines.removeValue(forKey: change.address)
                conflicts.removeValue(forKey: change.address)
            }
            drafts.removeValue(forKey: target)
        }

        lastFailure = nil
        onChange?(changeSet)
        onDidApply?(.success(changeSet))
    }

    private func writeAsync(
        _ changes: [EDSSettingErasedChange],
        asyncStore: any EDSSettingAsyncStore,
        written: inout [EDSSettingChange]
    ) async throws {
        var storedByStore: [EDSSettingStoreID: [EDSSettingErasedChange]] = [:]
        var computed: [EDSSettingErasedChange] = []

        for change in changes {
            switch change.address {
            case .stored(let store, _):
                storedByStore[store, default: []].append(change)
            case .computed:
                computed.append(change)
            }
        }

        for (_, group) in storedByStore {
            written.append(contentsOf: group.map(record(of:)))
            try await asyncStore.commitBatch(group)
        }

        for change in computed {
            guard let entry = entriesByAddress[change.address],
                  case .computed(_, _, _, let writeValue, _) = entry.source else {
                continue
            }
            written.append(record(of: change))
            if let value = change.value {
                try writeValue(value)
            }
        }
    }

    private func rollbackAsync(
        written: [EDSSettingChange],
        asyncStore: any EDSSettingAsyncStore,
        cause: Error
    ) async -> EDSSettingApplyFailure {
        var committedStores: [EDSSettingStoreID] = []
        var rolledBackStores: [EDSSettingStoreID] = []
        var failed: [EDSSettingAddress] = []

        for change in written {
            guard let old = change.oldValue else {
                switch change.address {
                case .stored:
                    do { try await asyncStore.remove(at: change.address) } catch { failed.append(change.address) }
                case .computed:
                    failed.append(change.address)
                }
                continue
            }
            do {
                switch change.address {
                case .stored(let storeID, _):
                    try await asyncStore.writeRaw(old, to: change.address)
                    if !committedStores.contains(storeID) { committedStores.append(storeID) }
                    if !rolledBackStores.contains(storeID) { rolledBackStores.append(storeID) }
                case .computed:
                    if let entry = entriesByAddress[change.address],
                       case .computed(_, _, _, let writeValue, _) = entry.source {
                        try writeValue(old)
                    }
                }
            } catch {
                failed.append(change.address)
            }
        }

        if !failed.isEmpty {
            reconciliation = EDSReconciliation(
                failedAddresses: failed,
                message: "部分设置已生效但回滚失败，请核对后重试"
            )
        }

        return EDSSettingApplyFailure(
            error: cause,
            committedStores: committedStores,
            rolledBackStores: rolledBackStores,
            needsReconciliation: !failed.isEmpty
        )
    }

    private func refreshConflictsAsync(for target: EDSCommitTarget) async throws {
        guard let draft = drafts[target] else { return }
        for address in draft.keys {
            guard let baseline = baselines[address] else { continue }
            let current = try await readCurrentAsync(address)
            let same = baseline.existed == (current != nil) && baseline.value == current
            if !same {
                conflicts[address] = EDSSettingConflict(
                    itemID: entriesByAddress[address]?.itemID ?? address.itemDebugDescription,
                    address: address,
                    baseline: baseline.value,
                    current: current
                )
            } else {
                conflicts.removeValue(forKey: address)
            }
        }
    }

    private func refreshAllConflictsAsync() async {
        for target in drafts.keys {
            try? await refreshConflictsAsync(for: target)
        }
    }

    private func readCurrentAsync(_ address: EDSSettingAddress) async throws -> EDSSettingStoredValue? {
        guard let entry = entriesByAddress[address] else { return nil }
        switch entry.source {
        case .stored:
            guard let asyncStore else { return nil }
            return try await asyncStore.readRaw(address)
        case .computed(_, _, let read, _, _):
            return try read()
        }
    }

    private func reloadCommittedAsync(asyncStore: any EDSSettingAsyncStore) async {
        for entry in entries {
            do {
                let raw: EDSSettingStoredValue?
                switch entry.source {
                case .stored:
                    raw = try await asyncStore.readRaw(entry.address)
                case .computed(_, _, let read, _, _):
                    raw = try read()
                }
                if let raw {
                    committed[entry.address] = raw
                } else {
                    committed.removeValue(forKey: entry.address)
                }
                loadErrors.removeValue(forKey: entry.address)
            } catch {
                loadErrors[entry.address] = error
            }
        }
    }
}

// MARK: - 调试辅助

extension EDSCommitTarget {
    var debugKey: String {
        switch self {
        case .page: return "page"
        case .section(let id): return "section:\(id)"
        }
    }
}
