import XCTest
@testable import EDSSettingKit

// MARK: - 测试辅助

private enum Prefs {
    static let autoUpdate = EDSSettingKey("general.autoUpdate", default: true)
    static let language = EDSSettingKey("general.language", default: "system")
    /// computed 源不是 Sendable，用函数而不是 static let。
    static func launchAtLogin() -> EDSSettingSource<Bool> {
        .computed(id: "system.launchAtLogin", read: { true }, write: { _ in })
    }
    static let stageBefore = EDSSettingKey("pipeline.before", default: "")
    static let stageDuring = EDSSettingKey("pipeline.during", default: "")
    static let stageAfter = EDSSettingKey("pipeline.after", default: "")
}

private func makeImmediatePage() -> EDSSettingPage {
    EDSSettingPage(
        id: "settings.general",
        title: "设置",
        sections: [
            EDSSettingSection(
                id: "general",
                header: "通用",
                style: .plain,
                items: [
                    EDSSettingItem(id: "autoUpdate", title: "自动更新", control: .toggle(.stored(Prefs.autoUpdate))),
                    EDSSettingItem(id: "launchAtLogin", title: "开机自启",
                                   control: .toggle(Prefs.launchAtLogin()),
                                   refreshesOnActivate: true),
                ]
            )
        ]
    )
}

private func makeStagedPage(validator: (any EDSSettingSectionValidating)? = nil) -> EDSSettingPage {
    EDSSettingPage(
        id: "settings.pipeline",
        sections: [
            EDSSettingSection(
                id: "pipeline",
                header: "流程",
                style: .carded,
                items: [
                    EDSSettingItem(id: "before", title: "流程前", control: .text(.stored(Prefs.stageBefore), placeholder: nil, kind: .plain)),
                    EDSSettingItem(id: "during", title: "流程中", control: .text(.stored(Prefs.stageDuring), placeholder: nil, kind: .plain)),
                    EDSSettingItem(id: "after", title: "流程后", control: .text(.stored(Prefs.stageAfter), placeholder: nil, kind: .plain)),
                ],
                commit: .staged(scope: .section),
                validator: validator
            )
        ]
    )
}

private struct AllStagesFilledValidator: EDSSettingSectionValidating {
    func validate(_ draft: EDSSettingDraftReading) -> [EDSSettingIssue] {
        let values = [draft.value(Prefs.stageBefore), draft.value(Prefs.stageDuring), draft.value(Prefs.stageAfter)]
        guard values.contains(where: \.isEmpty) else { return [] }
        return [EDSSettingIssue(itemID: "before", severity: .blocking, message: "三个阶段都要填")]
    }
}

// MARK: - 存储层

final class EDSSettingStoreTests: XCTestCase {

    func testMissingKeyFallsBackToDefault() throws {
        let store = EDSInMemoryStore()
        let read = try store.read(Prefs.autoUpdate)
        XCTAssertTrue(read.value)
        XCTAssertEqual(read.source, .defaulted)
    }

    func testNumericDriftIsRepaired() throws {
        let store = EDSInMemoryStore([
            Prefs.autoUpdate.address: .int(3)
        ])
        let read = try store.read(Prefs.autoUpdate)
        XCTAssertTrue(read.value)
        XCTAssertEqual(read.source, .repaired)
    }

    func testExplicitRemovalRestoresAbsentSemantics() throws {
        let store = EDSInMemoryStore()
        try store.write(true, for: Prefs.autoUpdate)
        XCTAssertNotNil(try store.readRaw(Prefs.autoUpdate.address))
        try store.remove(at: Prefs.autoUpdate.address)
        XCTAssertNil(try store.readRaw(Prefs.autoUpdate.address))
    }

    func testUserDefaultsRoundTrip() throws {
        let suiteName = "EDSSettingKitTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = EDSUserDefaultsStore(suites: [.suite(suiteName): defaults])
        let key = EDSSettingKey("roundtrip", default: false, store: .suite(suiteName))
        try store.write(true, for: key)
        XCTAssertTrue(try store.read(key).value)
    }
}

// MARK: - 声明校验

final class EDSSettingValidationTests: XCTestCase {

    func testDuplicateItemIDIsReported() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "same", title: "A", control: .toggle(.stored(Prefs.autoUpdate))),
                EDSSettingItem(id: "same", title: "B", control: .text(.stored(Prefs.language), placeholder: nil, kind: .plain)),
            ])
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D1" })
    }

    func testDuplicateAddressIsReported() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "a", title: "A", control: .toggle(.stored(Prefs.autoUpdate))),
                EDSSettingItem(id: "b", title: "B", control: .toggle(.stored(Prefs.autoUpdate))),
            ])
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D2" })
    }

    func testComputedInsideStagedBoundaryIsReported() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "a", title: "A", control: .toggle(Prefs.launchAtLogin())),
            ], commit: .staged(scope: .section))
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D4" })
    }

    func testMixedStagedScopesAreReported() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s1", items: [
                EDSSettingItem(id: "a", title: "A", control: .toggle(.stored(Prefs.autoUpdate))),
            ], commit: .staged(scope: .section)),
            EDSSettingSection(id: "s2", items: [
                EDSSettingItem(id: "b", title: "B", control: .text(.stored(Prefs.language), placeholder: nil, kind: .plain)),
            ], commit: .staged(scope: .page)),
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D5" })
    }

    func testEmptyPageIDIsReported() {
        let page = EDSSettingPage(id: "  ", sections: [])
        XCTAssertTrue(page.validate().contains { $0.code == "D10" })
    }
}

// MARK: - 会话

@MainActor
final class EDSSettingSessionTests: XCTestCase {

    func testImmediateWriteBroadcastsOnceAndUpdatesMirror() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: makeImmediatePage(), store: store)
        var changeSets: [EDSSettingChangeSet] = []
        session.onChange = { changeSets.append($0) }

        try session.set(false, for: .stored(Prefs.autoUpdate))

        XCTAssertEqual(changeSets.count, 1)
        XCTAssertEqual(store.snapshot[Prefs.autoUpdate.address], .bool(false))
        XCTAssertFalse(try session.value(for: Prefs.autoUpdate))
    }

    func testMirrorIsUpdatedBeforeOnChange() throws {
        let session = EDSSettingSession(page: makeImmediatePage(), store: EDSInMemoryStore())
        var observed: Bool?
        session.onChange = { _ in observed = try? session.value(for: Prefs.autoUpdate) }

        try session.set(false, for: .stored(Prefs.autoUpdate))

        XCTAssertEqual(observed, false, "onChange 回调里必须已经能读到新值")
    }

    func testComputedSourceIsReadOnInit() throws {
        let session = EDSSettingSession(page: makeImmediatePage(), store: EDSInMemoryStore())
        XCTAssertTrue(try session.value(for: Prefs.launchAtLogin()))
    }

    func testComputedWriteFailureRevertsWithoutBroadcast() throws {
        let session = EDSSettingSession(page: makeImmediatePage(), store: EDSInMemoryStore())
        var broadcasts = 0
        var failures = 0
        session.onChange = { _ in broadcasts += 1 }
        session.onDidApply = { if case .failure = $0 { failures += 1 } }

        let failing = EDSSettingSource<Bool>.computed(
            id: "system.failing",
            read: { true },
            write: { _ in throw NSError(domain: "test", code: 1) }
        )
        let page = EDSSettingPage(id: "p2", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "failing", title: "F", control: .toggle(failing)),
            ])
        ])
        let failingSession = EDSSettingSession(page: page, store: EDSInMemoryStore())
        failingSession.onChange = { _ in broadcasts += 1 }
        failingSession.onDidApply = { if case .failure = $0 { failures += 1 } }

        XCTAssertThrowsError(try failingSession.set(false, for: failing))
        XCTAssertEqual(broadcasts, 0)
        XCTAssertEqual(failures, 1)
    }

    func testDraftIsolationAndApply() throws {
        let page = makeStagedPage(validator: AllStagesFilledValidator())
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: page, store: store)
        let target = EDSCommitTarget.section("pipeline")

        try session.set("a", for: .stored(Prefs.stageBefore))
        XCTAssertNil(store.snapshot[Prefs.stageBefore.address], "暂存项不能写存储")
        XCTAssertTrue(session.dirtyTargets.contains(target))

        try session.set("b", for: .stored(Prefs.stageDuring))
        try session.set("c", for: .stored(Prefs.stageAfter))

        var changeSets: [EDSSettingChangeSet] = []
        session.onChange = { changeSets.append($0) }

        try session.apply(target)

        XCTAssertEqual(changeSets.count, 1)
        XCTAssertEqual(changeSets[0].changes.count, 3)
        XCTAssertEqual(store.snapshot[Prefs.stageAfter.address], .string("c"))
        XCTAssertFalse(session.isDirty(target))
    }

    func testValidationBlocksApply() throws {
        let page = makeStagedPage(validator: AllStagesFilledValidator())
        let session = EDSSettingSession(page: page, store: EDSInMemoryStore())
        try session.set("a", for: .stored(Prefs.stageBefore))

        XCTAssertThrowsError(try session.apply(.section("pipeline")))
    }

    func testRevertRestoresCommittedWithoutWriting() throws {
        let session = EDSSettingSession(page: makeStagedPage(), store: EDSInMemoryStore())
        try session.set("a", for: .stored(Prefs.stageBefore))
        session.revert(.section("pipeline"))
        XCTAssertEqual(try session.value(for: Prefs.stageBefore), "")
        XCTAssertTrue(session.dirtyTargets.isEmpty)
    }

    func testResetToDefaultsFillsDraftOnly() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: makeStagedPage(), store: store)
        try session.set("a", for: .stored(Prefs.stageBefore))
        try session.resetToDefaults(.section("pipeline"))
        XCTAssertEqual(try session.value(for: Prefs.stageBefore), "")
        XCTAssertNil(store.snapshot[Prefs.stageBefore.address])
    }

    func testConflictBlocksApplyUntilResolved() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: makeStagedPage(), store: store)
        let target = EDSCommitTarget.section("pipeline")

        try session.set("a", for: .stored(Prefs.stageBefore))
        // 外部修改同一地址
        try store.writeRaw(.string("external"), to: Prefs.stageBefore.address)
        try session.reload()

        XCTAssertEqual(session.conflicts(for: target).count, 1)
        XCTAssertThrowsError(try session.apply(target))

        try session.resolveConflict(itemID: "before", with: .keepDraft)
        XCTAssertTrue(session.conflicts(for: target).isEmpty)
    }

    func testLoadLatestDropsDraft() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: makeStagedPage(), store: store)
        try session.set("a", for: .stored(Prefs.stageBefore))
        try store.writeRaw(.string("external"), to: Prefs.stageBefore.address)
        try session.reload()

        try session.resolveConflict(itemID: "before", with: .loadLatest)

        XCTAssertEqual(try session.value(for: Prefs.stageBefore), "external")
        XCTAssertFalse(session.dirtyTargets.contains(.section("pipeline")))
    }

    func testCompensationRunsInReverseOrderOnFailure() throws {
        let store = EDSInMemoryStore()
        store.writeFailure = { address in
            address == Prefs.stageDuring.address ? NSError(domain: "test", code: 2) : nil
        }
        let session = EDSSettingSession(page: makeStagedPage(), store: store)
        var log: [String] = []

        session.onWillChange = { _, collector in
            collector.register { log.append("c1") }
            collector.register { log.append("c2") }
        }

        try session.set("a", for: .stored(Prefs.stageBefore))
        try session.set("b", for: .stored(Prefs.stageDuring))
        try session.set("c", for: .stored(Prefs.stageAfter))

        XCTAssertThrowsError(try session.apply(.section("pipeline")))
        XCTAssertEqual(log, ["c2", "c1"])
    }

    func testRollbackRestoresPreviouslyAbsentValueToAbsent() throws {
        let store = EDSInMemoryStore()
        store.writeFailure = { address in
            address == Prefs.stageAfter.address ? NSError(domain: "test", code: 3) : nil
        }
        let session = EDSSettingSession(page: makeStagedPage(), store: store)

        try session.set("a", for: .stored(Prefs.stageBefore))
        try session.set("b", for: .stored(Prefs.stageDuring))
        try session.set("c", for: .stored(Prefs.stageAfter))

        XCTAssertThrowsError(try session.apply(.section("pipeline")))
        XCTAssertNil(store.snapshot[Prefs.stageBefore.address], "原本不存在的值回滚后仍应不存在")
        XCTAssertNil(store.snapshot[Prefs.stageDuring.address])
    }

    func testFailureDoesNotBroadcast() throws {
        let store = EDSInMemoryStore()
        store.writeFailure = { _ in NSError(domain: "test", code: 4) }
        let session = EDSSettingSession(page: makeImmediatePage(), store: store)
        var broadcasts = 0
        var failure: EDSSettingApplyFailure?
        session.onChange = { _ in broadcasts += 1 }
        session.onDidApply = { if case .failure(let f) = $0 { failure = f } }

        XCTAssertThrowsError(try session.set(false, for: .stored(Prefs.autoUpdate)))
        XCTAssertEqual(broadcasts, 0)
        XCTAssertNotNil(failure)
    }

    func testUpdateDisplayOnlyKeepsDraft() throws {
        let session = EDSSettingSession(page: makeStagedPage(), store: EDSInMemoryStore())
        try session.set("a", for: .stored(Prefs.stageBefore))

        let renamed = EDSSettingPage(
            id: "settings.pipeline",
            sections: [
                EDSSettingSection(
                    id: "pipeline",
                    header: "流程（新文案）",
                    style: .carded,
                    items: [
                        EDSSettingItem(id: "before", title: "流程前（新）", control: .text(.stored(Prefs.stageBefore), placeholder: nil, kind: .plain)),
                        EDSSettingItem(id: "during", title: "流程中", control: .text(.stored(Prefs.stageDuring), placeholder: nil, kind: .plain)),
                        EDSSettingItem(id: "after", title: "流程后", control: .text(.stored(Prefs.stageAfter), placeholder: nil, kind: .plain)),
                    ],
                    commit: .staged(scope: .section)
                )
            ]
        )
        try session.update(page: renamed, policy: .displayOnly)
        XCTAssertEqual(try session.value(for: Prefs.stageBefore), "a")
    }

    func testUpdateDisplayOnlyRejectsStructuralChange() throws {
        let session = EDSSettingSession(page: makeStagedPage(), store: EDSInMemoryStore())
        let changed = EDSSettingPage(id: "settings.pipeline", sections: [])
        XCTAssertThrowsError(try session.update(page: changed, policy: .displayOnly))
    }
}

// MARK: - 动作

@MainActor
final class EDSSettingActionTests: XCTestCase {

    private func makeActionPage() -> EDSSettingPage {
        EDSSettingPage(id: "settings.actions", sections: [
            EDSSettingSection(id: "actions", items: [
                EDSSettingItem(id: "cleanup", title: "清理", control: .action(EDSSettingAction(run: { _ in }))),
            ])
        ])
    }

    func testPrepareConfirmationThenRun() async throws {
        let session = EDSSettingSession(page: makeActionPage(), store: EDSInMemoryStore())
        var order: [String] = []
        session.confirmHandler = { _ in
            order.append("confirm")
            return true
        }

        let confirmation = EDSSettingConfirmation(title: "确认", confirmTitle: "删除", isDestructive: true)
        let action = EDSSettingAction(
            prepare: {
                order.append("prepare")
                return confirmation
            },
            run: { _ in order.append("run") }
        )

        await session.performAction(id: "cleanup", action).value

        XCTAssertEqual(order, ["prepare", "confirm", "run"])
        XCTAssertEqual(session.actionState(for: "cleanup"), .succeeded)
    }

    func testDeclinedConfirmationCancels() async throws {
        let session = EDSSettingSession(page: makeActionPage(), store: EDSInMemoryStore())
        session.confirmHandler = { _ in false }
        var executed = false
        let action = EDSSettingAction(
            confirmation: EDSSettingConfirmation(title: "确认", confirmTitle: "删除"),
            run: { _ in executed = true }
        )

        await session.performAction(id: "cleanup", action).value

        XCTAssertFalse(executed)
        XCTAssertEqual(session.actionState(for: "cleanup"), .cancelled)
    }

    func testActionFailureIsReported() async throws {
        let session = EDSSettingSession(page: makeActionPage(), store: EDSInMemoryStore())
        let action = EDSSettingAction(run: { _ in throw NSError(domain: "test", code: 9) })

        await session.performAction(id: "cleanup", action).value

        guard case .failed = session.actionState(for: "cleanup") else {
            return XCTFail("应进入 failed 状态")
        }
    }

    func testActionRejectsReentry() async throws {
        let session = EDSSettingSession(page: makeActionPage(), store: EDSInMemoryStore())
        var runs = 0
        let action = EDSSettingAction(run: { _ in
            runs += 1
            try await Task.sleep(nanoseconds: 50_000_000)
        })

        let first = session.performAction(id: "cleanup", action)
        _ = session.performAction(id: "cleanup", action)
        await first.value

        XCTAssertEqual(runs, 1)
    }
}

// MARK: - 提交条状态

@MainActor
final class EDSSettingCommitBarStateTests: XCTestCase {

    func testNoChangesHidesBar() {
        let session = EDSSettingSession(page: makeStagedPage(), store: EDSInMemoryStore())
        let state = session.commitBarState(for: .section("pipeline"))
        XCTAssertFalse(state.isVisible)
        XCTAssertFalse(state.canApply)
    }

    func testDirtyWithoutIssuesCanApply() {
        let session = EDSSettingSession(page: makeStagedPage(), store: EDSInMemoryStore())
        try? session.set("a", for: .stored(Prefs.stageBefore))
        let state = session.commitBarState(for: .section("pipeline"))
        XCTAssertTrue(state.isVisible)
        XCTAssertTrue(state.canApply)
    }

    func testBlockingIssueDisablesApply() {
        let page = makeStagedPage(validator: AllStagesFilledValidator())
        let session = EDSSettingSession(page: page, store: EDSInMemoryStore())
        try? session.set("a", for: .stored(Prefs.stageBefore))
        let state = session.commitBarState(for: .section("pipeline"))
        XCTAssertTrue(state.isVisible)
        XCTAssertFalse(state.canApply)
        XCTAssertEqual(state.blockingIssues.count, 1)
    }

    func testConflictDisablesApply() {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: makeStagedPage(), store: store)
        try? session.set("a", for: .stored(Prefs.stageBefore))
        try? store.writeRaw(.string("external"), to: Prefs.stageBefore.address)
        try? session.reload()

        let state = session.commitBarState(for: .section("pipeline"))
        XCTAssertTrue(state.isVisible)
        XCTAssertFalse(state.canApply)
        XCTAssertEqual(state.conflicts.count, 1)
    }
}
