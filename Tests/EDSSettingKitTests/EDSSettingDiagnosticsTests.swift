import XCTest
@testable import EDSSettingKit

@MainActor
final class EDSSettingDiagnosticsTests: XCTestCase {

    private let advanced = EDSSettingKey("diag.advanced", default: false)
    private let note = EDSSettingKey("diag.note", default: "")
    private let staged = EDSSettingKey("diag.staged", default: "")

    private func page(schemaVersion: Int = 1, migrations: [EDSSettingMigration] = []) -> EDSSettingPage {
        EDSSettingPage(
            id: "diag.page",
            sections: [
                EDSSettingSection(id: "s", items: [
                    EDSSettingItem(id: "advanced", title: "高级", control: .toggle(.stored(advanced))),
                    EDSSettingItem(
                        id: "note",
                        title: "备注",
                        control: .text(.stored(note), placeholder: nil, kind: .plain),
                        visibility: .shownWhen(.equals(advanced, true))
                    ),
                    EDSSettingItem(
                        id: "staged",
                        title: "暂存",
                        control: .text(.stored(staged), placeholder: nil, kind: .plain)
                    ),
                    EDSSettingItem(
                        id: "action",
                        title: "动作",
                        control: .action(EDSSettingAction(run: { _ in }))
                    ),
                ], commit: .staged(scope: .section)),
            ],
            schemaVersion: schemaVersion,
            migrations: migrations
        )
    }

    func testSnapshotCoversAllItemsAndTracksDirty() throws {
        let session = EDSSettingSession(page: page(), store: EDSInMemoryStore())
        try session.set("draft", for: .stored(staged))

        let snapshot = session.diagnostics()

        XCTAssertEqual(snapshot.rows.count, 4)
        let stagedRow = snapshot.rows.first { $0.id == "action" }
        XCTAssertNotNil(stagedRow)
        XCTAssertEqual(stagedRow?.address, nil)

        XCTAssertEqual(snapshot.rows.first { $0.id == "staged" }?.isDirty, true)

        let noteRow = snapshot.rows.first { $0.id == "note" }
        XCTAssertEqual(noteRow?.isVisible, false, "高级关闭时备注应不可见")
        XCTAssertEqual(noteRow?.isEnabled, true)
    }

    func testSnapshotReportsConflictAndReadError() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: page(), store: store)
        try session.set("draft", for: .stored(staged))
        try store.writeRaw(.string("external"), to: staged.address)
        try session.reload()

        store.readFailure = { address in
            address == self.note.address ? NSError(domain: "read", code: 1) : nil
        }
        try? session.reload()

        let snapshot = session.diagnostics()
        XCTAssertNotNil(snapshot.rows.first { $0.id == "staged" }?.conflict)
        XCTAssertNotNil(snapshot.rows.first { $0.id == "note" }?.readError)
    }

    func testSnapshotSurfacesMigrationFailure() {
        let store = EDSInMemoryStore([EDSSettingSchema.versionAddress(for: "diag.page"): .int(1)])
        let session = EDSSettingSession(
            page: page(schemaVersion: 2, migrations: []),
            store: store
        )

        let snapshot = session.diagnostics()
        XCTAssertNotNil(snapshot.migrationFailure)
        XCTAssertEqual(snapshot.schemaVersion, 2)
    }

    func testSnapshotSurfacesDeclarationWarnings() {
        let pageWithWarning = EDSSettingPage(
            id: "diag.warning",
            sections: [
                EDSSettingSection(id: "a", items: [
                    EDSSettingItem(id: "a", title: "A", control: .toggle(.stored(advanced))),
                ], commit: .staged(scope: .section)),
                EDSSettingSection(id: "b", items: [
                    EDSSettingItem(
                        id: "b",
                        title: "B",
                        control: .text(.stored(note), placeholder: nil, kind: .plain),
                        visibility: .shownWhen(.equals(advanced, true))
                    ),
                ], commit: .staged(scope: .section)),
            ]
        )
        let session = EDSSettingSession(page: pageWithWarning, store: EDSInMemoryStore())

        XCTAssertTrue(session.diagnostics().declarationIssues.contains { $0.code == "D8c" })
    }
}
