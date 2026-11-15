import XCTest
@testable import EDSSettingKit

// MARK: - 假后端

private final class FakeKeychainBackend: EDSKeychainBackend {
    var storage: [String: Data] = [:]
    var failure: Error?

    private func key(_ service: String, _ account: String) -> String { "\(service)|\(account)" }

    func read(service: String, account: String, accessGroup: String?) throws -> Data? {
        if let failure { throw failure }
        return storage[key(service, account)]
    }

    func write(
        _ data: Data,
        service: String,
        account: String,
        accessGroup: String?,
        accessibility: CFString
    ) throws {
        if let failure { throw failure }
        storage[key(service, account)] = data
    }

    func delete(service: String, account: String, accessGroup: String?) throws {
        if let failure { throw failure }
        storage.removeValue(forKey: key(service, account))
    }
}

private final class Box { var value: String = "" }

@MainActor
final class EDSKeychainStoreTests: XCTestCase {

    private func makeStore() -> (EDSKeychainStore, FakeKeychainBackend) {
        let backend = FakeKeychainBackend()
        let store = EDSKeychainStore(
            configuration: .init(service: "com.example.settingkit.tests"),
            backend: backend
        )
        return (store, backend)
    }

    func testRoundTripAllValueKinds() throws {
        let (store, _) = makeStore()
        let boolKey = EDSSettingKey("k.bool", default: false)
        let intKey = EDSSettingKey("k.int", default: 0)
        let doubleKey = EDSSettingKey("k.double", default: 0.0)
        let stringKey = EDSSettingKey("k.string", default: "")

        try store.write(true, for: boolKey)
        try store.write(42, for: intKey)
        try store.write(1.5, for: doubleKey)
        try store.write("sk-xxx", for: stringKey)

        XCTAssertEqual(try store.read(boolKey).value, true)
        XCTAssertEqual(try store.read(intKey).value, 42)
        XCTAssertEqual(try store.read(doubleKey).value, 1.5)
        XCTAssertEqual(try store.read(stringKey).value, "sk-xxx")
        XCTAssertEqual(try store.read(stringKey).source, .stored)
    }

    func testMissingValueIsAbsentNotDefault() throws {
        let (store, _) = makeStore()
        let key = EDSSettingKey("k.missing", default: "fallback")
        let read = try store.read(key)
        XCTAssertEqual(read.value, "fallback")
        XCTAssertEqual(read.source, .defaulted)
    }

    func testRemoveMakesValueAbsentAgain() throws {
        let (store, _) = makeStore()
        let key = EDSSettingKey("k.remove", default: "")
        try store.write("value", for: key)
        try store.remove(at: key.address)
        XCTAssertNil(try store.readRaw(key.address))
        XCTAssertEqual(try store.read(key).source, .defaulted)
    }

    func testSuiteAndStandardDoNotCollide() throws {
        let (store, backend) = makeStore()
        let standard = EDSSettingKey("shared", default: "")
        let suite = EDSSettingKey("shared", default: "", store: .suite("group.example"))

        try store.write("a", for: standard)
        try store.write("b", for: suite)

        XCTAssertEqual(try store.read(standard).value, "a")
        XCTAssertEqual(try store.read(suite).value, "b")
        XCTAssertEqual(backend.storage.count, 2)
    }

    func testComputedAddressIsRejected() {
        let (store, _) = makeStore()
        XCTAssertThrowsError(try store.readRaw(.computed(id: "system.foo")))
    }

    func testWriteFailurePropagates() {
        let (store, backend) = makeStore()
        backend.failure = NSError(domain: "keychain", code: 1)
        XCTAssertThrowsError(try store.write(true, for: EDSSettingKey("k.fail", default: false)))
    }

    func testCorruptedValueThrows() throws {
        let (store, backend) = makeStore()
        let key = EDSSettingKey("k.corrupt", default: "")
        backend.storage["com.example.settingkit.tests|k.corrupt"] = Data("garbage".utf8)
        XCTAssertThrowsError(try store.readRaw(key.address))
    }

    func testSessionIntegrationWritesThroughKeychainStore() throws {
        let (store, backend) = makeStore()
        let token = EDSSettingKey("auth.token", default: "")
        let region = EDSSettingKey("auth.region", default: "")
        let page = EDSSettingPage(id: "keychain", sections: [
            EDSSettingSection(id: "auth", items: [
                EDSSettingItem(id: "token", title: "Token", control: .text(.stored(token), placeholder: nil, kind: .secure)),
                EDSSettingItem(id: "region", title: "Region", control: .text(.stored(region), placeholder: nil, kind: .plain)),
            ], commit: .staged(scope: .section))
        ])
        let session = EDSSettingSession(page: page, store: store)

        try session.set("sk-123", for: .stored(token))
        try session.set("eastasia", for: .stored(region))
        XCTAssertEqual(backend.storage.count, 0, "暂存模式不应提前写 Keychain")

        try session.apply(.section("auth"))

        XCTAssertEqual(backend.storage.count, 2)
        XCTAssertEqual(try session.value(for: token), "sk-123")
        XCTAssertEqual(try session.value(for: region), "eastasia")
    }
}
