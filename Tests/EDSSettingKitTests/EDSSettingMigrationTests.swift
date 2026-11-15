import XCTest
@testable import EDSSettingKit

@MainActor
final class EDSSettingMigrationTests: XCTestCase {

    private let value = EDSSettingKey("mig.value", default: "")

    private func page(
        schemaVersion: Int,
        migrations: [EDSSettingMigration] = []
    ) -> EDSSettingPage {
        EDSSettingPage(
            id: "mig.page",
            sections: [
                EDSSettingSection(id: "s", items: [
                    EDSSettingItem(id: "value", title: "值", control: .text(.stored(value), placeholder: nil, kind: .plain)),
                ])
            ],
            schemaVersion: schemaVersion,
            migrations: migrations
        )
    }

    private func versionAddress() -> EDSSettingAddress {
        EDSSettingSchema.versionAddress(for: "mig.page")
    }

    func testBaselineDoesNotWriteVersionMetadata() throws {
        let store = EDSInMemoryStore()
        _ = EDSSettingSession(page: page(schemaVersion: 1), store: store)
        XCTAssertNil(try store.readRaw(versionAddress()), "基线版本不应在宿主存储里留元数据")
    }

    func testUpgradeRunsMigrationAndAdvancesVersion() throws {
        let store = EDSInMemoryStore([versionAddress(): .int(1), value.address: .string("old")])
        var ran = 0

        _ = EDSSettingSession(
            page: page(
                schemaVersion: 2,
                migrations: [
                    EDSSettingMigration(from: 1, to: 2) {
                        ran += 1
                        try store.writeRaw(.string("migrated"), to: self.value.address)
                    }
                ]
            ),
            store: store
        )

        XCTAssertEqual(ran, 1)
        XCTAssertEqual(try store.readRaw(versionAddress())?.intValue, 2)
        XCTAssertEqual(try store.readRaw(value.address), .string("migrated"))
    }

    func testMigrationChainRunsInOrder() throws {
        let store = EDSInMemoryStore([versionAddress(): .int(1)])
        var order: [String] = []

        _ = EDSSettingSession(
            page: page(
                schemaVersion: 3,
                migrations: [
                    EDSSettingMigration(from: 1, to: 2) { order.append("1→2") },
                    EDSSettingMigration(from: 2, to: 3) { order.append("2→3") },
                ]
            ),
            store: store
        )

        XCTAssertEqual(order, ["1→2", "2→3"])
        XCTAssertEqual(try store.readRaw(versionAddress())?.intValue, 3)
    }

    func testMissingStepIsReportedAndVersionFrozen() throws {
        let store = EDSInMemoryStore([versionAddress(): .int(1)])
        let session = EDSSettingSession(
            page: page(
                schemaVersion: 3,
                migrations: [EDSSettingMigration(from: 1, to: 2) {}]
            ),
            store: store
        )

        XCTAssertEqual(session.migrationFailure as? EDSSettingMigrationError, .missingStep(from: 2, to: 3))
        XCTAssertEqual(try store.readRaw(versionAddress())?.intValue, 1)
    }

    func testAlreadyCurrentDoesNotRunMigrations() throws {
        let store = EDSInMemoryStore([versionAddress(): .int(2)])
        var ran = false

        _ = EDSSettingSession(
            page: page(schemaVersion: 2, migrations: [EDSSettingMigration(from: 1, to: 2) { ran = true }]),
            store: store
        )

        XCTAssertFalse(ran)
        XCTAssertEqual(try store.readRaw(versionAddress())?.intValue, 2)
    }

    func testMigrationFailureFromClosureIsCaptured() throws {
        let store = EDSInMemoryStore([versionAddress(): .int(1)])
        let session = EDSSettingSession(
            page: page(
                schemaVersion: 2,
                migrations: [EDSSettingMigration(from: 1, to: 2) {
                    throw NSError(domain: "migration", code: 1)
                }]
            ),
            store: store
        )

        XCTAssertNotNil(session.migrationFailure)
        XCTAssertEqual(try store.readRaw(versionAddress())?.intValue, 1)
    }
}
