import XCTest
@testable import EDSSettingKit

// MARK: - 异步假后端

private actor FakeAsyncStore: EDSSettingAsyncStore {
    private var storage: [EDSSettingAddress: EDSSettingStoredValue]
    private var failingAddresses: Set<EDSSettingAddress> = []

    init(_ initial: [EDSSettingAddress: EDSSettingStoredValue] = [:]) {
        self.storage = initial
    }

    func failWrites(on address: EDSSettingAddress) {
        failingAddresses.insert(address)
    }

    func readRaw(_ address: EDSSettingAddress) async throws -> EDSSettingStoredValue? {
        storage[address]
    }

    func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) async throws {
        if failingAddresses.contains(address) {
            throw NSError(domain: "async", code: 1)
        }
        storage[address] = value
    }

    func remove(at address: EDSSettingAddress) async throws {
        storage.removeValue(forKey: address)
    }

    func commitBatch(_ changes: [EDSSettingErasedChange]) async throws {
        for change in changes {
            if let value = change.value {
                try await writeRaw(value, to: change.address)
            } else {
                try await remove(at: change.address)
            }
        }
    }

    func snapshot() -> [EDSSettingAddress: EDSSettingStoredValue] { storage }
    func count() -> Int { storage.count }
}

// MARK: - 测试

@MainActor
final class EDSSettingAsyncSessionTests: XCTestCase {

    private let autoUpdate = EDSSettingKey("async.autoUpdate", default: true)
    private let note = EDSSettingKey("async.note", default: "")
    private let pipeline = EDSSettingKey("async.pipeline", default: "")

    private func immediatePage() -> EDSSettingPage {
        EDSSettingPage(id: "async.page", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "autoUpdate", title: "自动更新", control: .toggle(.stored(autoUpdate))),
            ])
        ])
    }

    private func stagedPage() -> EDSSettingPage {
        EDSSettingPage(id: "async.staged", sections: [
            EDSSettingSection(id: "p", items: [
                EDSSettingItem(id: "note", title: "备注", control: .text(.stored(note), placeholder: nil, kind: .plain)),
                EDSSettingItem(id: "pipeline", title: "流程", control: .text(.stored(pipeline), placeholder: nil, kind: .plain)),
            ], commit: .staged(scope: .section))
        ])
    }

    func testSessionRecognizesAsyncStore() async {
        let store = FakeAsyncStore()
        let session = EDSSettingSession(page: immediatePage(), asyncStore: store)
        XCTAssertTrue(session.isAsyncStore)
        XCTAssertNil(session.store)
    }

    /// 在非 async 闭包里调用，确保解析到同步重载。
    private func assertSyncThrows(_ body: () throws -> Void) {
        do {
            try body()
            XCTFail("同步 API 在异步存储会话上应当抛错")
        } catch {
            // 预期
        }
    }

    func testSyncMethodsAreRejectedForAsyncStore() async throws {
        let store = FakeAsyncStore()
        let staged = EDSSettingSession(page: stagedPage(), asyncStore: store)
        let immediate = EDSSettingSession(page: immediatePage(), asyncStore: store)

        assertSyncThrows { try staged.reload() }
        assertSyncThrows { try immediate.set(false, for: .stored(autoUpdate)) }

        try await staged.set("a", for: .stored(note))
        assertSyncThrows { try staged.apply(.section("p")) }
    }

    func testInitialValuesLoadThroughAsyncReload() async throws {
        let store = FakeAsyncStore([autoUpdate.address: .bool(false)])
        let session = EDSSettingSession(page: immediatePage(), asyncStore: store)

        try await session.reload()

        XCTAssertFalse(try session.value(for: autoUpdate))
    }

    func testStagedApplyCommitsOnceAndBroadcastsOnce() async throws {
        let store = FakeAsyncStore()
        let session = EDSSettingSession(page: stagedPage(), asyncStore: store)
        var changeSets: [EDSSettingChangeSet] = []
        session.onChange = { changeSets.append($0) }

        try await session.set("a", for: .stored(note))
        try await session.set("b", for: .stored(pipeline))
        let beforeApply = await store.count()
        XCTAssertEqual(beforeApply, 0, "暂存模式不应提前落盘")

        try await session.apply(.section("p"))

        let afterApply = await store.count()
        XCTAssertEqual(afterApply, 2)
        XCTAssertEqual(changeSets.count, 1)
        XCTAssertEqual(changeSets[0].changes.count, 2)
        XCTAssertEqual(try session.value(for: note), "a")
        XCTAssertFalse(session.isApplying)
    }

    func testApplyFailureRollsBackAndReports() async throws {
        let store = FakeAsyncStore()
        await store.failWrites(on: note.address)
        let session = EDSSettingSession(page: stagedPage(), asyncStore: store)
        var failure: EDSSettingApplyFailure?
        session.onDidApply = { if case .failure(let value) = $0 { failure = value } }

        try await session.set("a", for: .stored(note))
        try await session.set("b", for: .stored(pipeline))

        do {
            try await session.apply(.section("p"))
            XCTFail("应当抛出错误")
        } catch {
            XCTAssertNotNil(failure)
        }
        let snapshot = await store.snapshot()
        XCTAssertNil(snapshot[note.address])
        XCTAssertNil(snapshot[pipeline.address])
    }

    func testOptimisticImmediateWriteUpdatesMirrorSynchronously() async throws {
        let store = FakeAsyncStore()
        let session = EDSSettingSession(page: immediatePage(), asyncStore: store)
        var changeSets: [EDSSettingChangeSet] = []
        session.onChange = { changeSets.append($0) }

        session.setOptimistically(false, for: .stored(autoUpdate))

        XCTAssertFalse(try session.value(for: autoUpdate), "镜像应同步更新")
        XCTAssertTrue(session.pendingWriteCountForTesting > 0)

        await session.flushPendingWrites()

        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[autoUpdate.address], .bool(false))
        XCTAssertEqual(changeSets.count, 1)
    }

    func testOptimisticWriteFailureRevertsMirrorAndBroadcastsRevert() async throws {
        let store = FakeAsyncStore()
        await store.failWrites(on: autoUpdate.address)
        let session = EDSSettingSession(page: immediatePage(), asyncStore: store)
        var triggers: [EDSChangeTrigger] = []
        var failure: EDSSettingApplyFailure?
        session.onChange = { triggers.append($0.trigger) }
        session.onDidApply = { if case .failure(let value) = $0 { failure = value } }

        session.setOptimistically(false, for: .stored(autoUpdate))
        XCTAssertFalse(try session.value(for: autoUpdate))

        await session.flushPendingWrites()

        XCTAssertTrue(try session.value(for: autoUpdate), "落盘失败应回滚镜像")
        XCTAssertEqual(triggers.count, 2)
        if case .reverted = triggers[1] {} else {
            XCTFail("第二次广播应是 .reverted")
        }
        XCTAssertNotNil(failure)
    }

    func testAwaitedSetDoesNotBroadcastBeforePersist() async throws {
        let store = FakeAsyncStore()
        await store.failWrites(on: autoUpdate.address)
        let session = EDSSettingSession(page: immediatePage(), asyncStore: store)
        var broadcasts = 0
        session.onChange = { _ in broadcasts += 1 }

        do {
            try await session.set(false, for: .stored(autoUpdate))
            XCTFail("应当抛出错误")
        } catch {
            XCTAssertEqual(broadcasts, 0, "等待型写入失败时不应广播")
        }
        XCTAssertTrue(try session.value(for: autoUpdate))
    }
}
