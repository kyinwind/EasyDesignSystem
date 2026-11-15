import XCTest
@testable import EDSSettingKit

@MainActor
final class EDSSettingLeaveBehaviorTests: XCTestCase {

    private let note = EDSSettingKey("leave.note", default: "")
    private let other = EDSSettingKey("leave.other", default: "")

    private func page() -> EDSSettingPage {
        EDSSettingPage(id: "leave", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "note", title: "备注", control: .text(.stored(note), placeholder: nil, kind: .plain)),
                EDSSettingItem(id: "other", title: "其他", control: .text(.stored(other), placeholder: nil, kind: .plain)),
            ], commit: .staged(scope: .section))
        ])
    }

    func testDiscardAllDraftsClearsDirtyStateAndConflicts() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: page(), store: store)
        let target = EDSCommitTarget.section("s")

        try session.set("draft", for: .stored(note))
        try store.writeRaw(.string("external"), to: note.address)
        try session.reload()
        XCTAssertFalse(session.conflicts(for: target).isEmpty)

        session.discardAllDrafts()

        XCTAssertTrue(session.dirtyTargets.isEmpty)
        XCTAssertTrue(session.conflicts(for: target).isEmpty)
        XCTAssertEqual(try session.value(for: note), "external", "丢弃草稿后应回到已提交值")
    }

    func testKeepBehaviorLeavesDraftIntact() throws {
        let session = EDSSettingSession(page: page(), store: EDSInMemoryStore())
        try session.set("draft", for: .stored(note))

        // `.keep` 不调用 discardAllDrafts，草稿保持
        XCTAssertTrue(session.isDirty(.section("s")))
        XCTAssertEqual(try session.value(for: note), "draft")
    }
}
