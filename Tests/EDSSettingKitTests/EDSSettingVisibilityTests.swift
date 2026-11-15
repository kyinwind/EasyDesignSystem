import XCTest
@testable import EDSSettingKit

// MARK: - 测试辅助

private enum CondKeys {
    static let advanced = EDSSettingKey("cond.advanced", default: false)
    static let quality = EDSSettingKey("cond.quality", default: 0.5)
    static let note = EDSSettingKey("cond.note", default: "")
    static let mode = EDSSettingKey("cond.mode", default: "")
    static let otherStore = EDSSettingKey("cond.other", default: "", store: .suite("cond.other"))
}

private func conditionalPage(staged: Bool) -> EDSSettingPage {
    EDSSettingPage(
        id: "cond.page",
        sections: [
            EDSSettingSection(
                id: "cond.section",
                items: [
                    EDSSettingItem(
                        id: "advanced",
                        title: "高级",
                        control: .toggle(.stored(CondKeys.advanced))
                    ),
                    EDSSettingItem(
                        id: "quality",
                        title: "画质",
                        control: .number(.stored(CondKeys.quality), range: 0...1, step: 0.05, style: .slider),
                        visibility: .shownWhen(.equals(CondKeys.advanced, true))
                    ),
                    EDSSettingItem(
                        id: "note",
                        title: "备注",
                        control: .text(.stored(CondKeys.note), placeholder: nil, kind: .plain),
                        visibility: .disabledWhen(.equals(CondKeys.advanced, false))
                    ),
                ],
                commit: staged ? .staged(scope: .section) : nil
            )
        ]
    )
}

private final class CapturingValidator: EDSSettingSectionValidating {
    var qualityVisible: Bool?
    var noteEnabled: Bool?
    var noteValue: String?

    func validate(_ draft: EDSSettingDraftReading) -> [EDSSettingIssue] {
        qualityVisible = draft.isVisible(itemID: "quality")
        noteEnabled = draft.isEnabled(itemID: "note")
        noteValue = draft.value(CondKeys.note)
        return []
    }
}

// MARK: - 条件原语

final class EDSSettingConditionTests: XCTestCase {

    private let values: [EDSSettingAddress: EDSSettingStoredValue] = [
        CondKeys.advanced.address: .bool(true),
        CondKeys.mode.address: .string("zh,en"),
    ]

    private func lookup(_ address: EDSSettingAddress) -> EDSSettingStoredValue? {
        values[address]
    }

    func testEquals() {
        XCTAssertTrue(EDSSettingCondition.equals(CondKeys.advanced, true).isSatisfied(lookup: lookup))
        XCTAssertFalse(EDSSettingCondition.equals(CondKeys.advanced, false).isSatisfied(lookup: lookup))
    }

    func testEqualsRepairsNumericDrift() {
        let address = CondKeys.quality.address
        let lookup: (EDSSettingAddress) -> EDSSettingStoredValue? = { _ in .int(1) }
        XCTAssertTrue(EDSSettingCondition.equals(CondKeys.quality, 1.0).isSatisfied(lookup: lookup))
        _ = address
    }

    func testContainsMatchesTokenNotSubstring() {
        XCTAssertTrue(EDSSettingCondition.contains(CondKeys.mode, "en").isSatisfied(lookup: lookup))
        XCTAssertFalse(EDSSettingCondition.contains(CondKeys.mode, "e").isSatisfied(lookup: lookup))
    }

    func testAllAnyNot() {
        let t = EDSSettingCondition.equals(CondKeys.advanced, true)
        let f = EDSSettingCondition.equals(CondKeys.advanced, false)

        XCTAssertTrue(EDSSettingCondition.all([t, .not(f)]).isSatisfied(lookup: lookup))
        XCTAssertFalse(EDSSettingCondition.all([t, f]).isSatisfied(lookup: lookup))
        XCTAssertTrue(EDSSettingCondition.any([f, t]).isSatisfied(lookup: lookup))
        XCTAssertTrue(EDSSettingCondition.not(f).isSatisfied(lookup: lookup))
    }

    func testMissingValueIsNotSatisfied() {
        let missing = EDSSettingKey("cond.missing", default: true)
        XCTAssertFalse(EDSSettingCondition.equals(missing, true).isSatisfied(lookup: lookup))
    }
}

// MARK: - 效果映射

@MainActor
final class EDSSettingVisibilityEffectTests: XCTestCase {

    func testShownEffectHidesUntilConditionMet() throws {
        let session = EDSSettingSession(page: conditionalPage(staged: false), store: EDSInMemoryStore())

        XCTAssertFalse(session.isVisible(itemID: "quality"))
        try session.set(true, for: .stored(CondKeys.advanced))
        XCTAssertTrue(session.isVisible(itemID: "quality"))
    }

    func testDisabledEffectKeepsRowVisible() throws {
        let session = EDSSettingSession(page: conditionalPage(staged: false), store: EDSInMemoryStore())

        XCTAssertTrue(session.isVisible(itemID: "note"))
        XCTAssertFalse(session.isEnabled(itemID: "note"))

        try session.set(true, for: .stored(CondKeys.advanced))
        XCTAssertTrue(session.isEnabled(itemID: "note"))
    }

    func testHiddenEffectAndEnabledEffect() throws {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "advanced", title: "高级", control: .toggle(.stored(CondKeys.advanced))),
                EDSSettingItem(
                    id: "hidden",
                    title: "隐藏",
                    control: .text(.stored(CondKeys.note), placeholder: nil, kind: .plain),
                    visibility: .hiddenWhen(.equals(CondKeys.advanced, true))
                ),
                EDSSettingItem(
                    id: "enabled",
                    title: "启用",
                    control: .text(.stored(CondKeys.mode), placeholder: nil, kind: .plain),
                    visibility: .enabledWhen(.equals(CondKeys.advanced, true))
                ),
            ])
        ])
        let session = EDSSettingSession(page: page, store: EDSInMemoryStore())

        XCTAssertTrue(session.isVisible(itemID: "hidden"))
        XCTAssertFalse(session.isEnabled(itemID: "enabled"))

        try session.set(true, for: .stored(CondKeys.advanced))
        XCTAssertFalse(session.isVisible(itemID: "hidden"))
        XCTAssertTrue(session.isEnabled(itemID: "enabled"))
    }

    func testDraftValueDrivesVisibility() throws {
        let session = EDSSettingSession(page: conditionalPage(staged: true), store: EDSInMemoryStore())

        XCTAssertFalse(session.isVisible(itemID: "quality"))
        try session.set(true, for: .stored(CondKeys.advanced))
        XCTAssertTrue(session.isVisible(itemID: "quality"), "暂存草稿应参与求值")
    }

    func testHiddenItemStillCommitsDraftValue() throws {
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: conditionalPage(staged: true), store: store)

        // 先填画质，再把高级模式关掉 → 画质隐藏，但草稿值保留
        try session.set(0.8, for: .stored(CondKeys.quality))
        try session.set(false, for: .stored(CondKeys.advanced))

        XCTAssertFalse(session.isVisible(itemID: "quality"))
        try session.apply(.section("cond.section"))

        XCTAssertEqual(store.snapshot[CondKeys.quality.address], .double(0.8))
    }

    func testValidatorSeesVisibilityAndEnabledState() throws {
        let validator = CapturingValidator()
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(
                id: "s",
                items: conditionalPage(staged: false).sections[0].items,
                validator: validator
            )
        ])
        let session = EDSSettingSession(page: page, store: EDSInMemoryStore())

        let target = EDSCommitTarget.section("s")
        _ = session.issues(for: target)

        XCTAssertEqual(validator.qualityVisible, false)
        XCTAssertEqual(validator.noteEnabled, false)
        XCTAssertEqual(validator.noteValue, "")
    }
}

// MARK: - D8 声明校验

final class EDSSettingConditionValidationTests: XCTestCase {

    func testUnreferencedKeyIsReported() {
        let missing = EDSSettingKey("cond.missing", default: true)
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(
                    id: "a",
                    title: "A",
                    control: .toggle(.stored(CondKeys.advanced)),
                    visibility: .shownWhen(.equals(missing, true))
                ),
            ])
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D8a" })
    }

    func testCrossStoreReferenceIsReported() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(id: "a", title: "A", control: .toggle(.stored(CondKeys.advanced))),
                EDSSettingItem(
                    id: "other",
                    title: "Other",
                    control: .text(.stored(CondKeys.otherStore), placeholder: nil, kind: .plain)
                ),
                EDSSettingItem(
                    id: "b",
                    title: "B",
                    control: .text(.stored(CondKeys.note), placeholder: nil, kind: .plain),
                    visibility: .shownWhen(.equals(CondKeys.otherStore, ""))
                ),
            ])
        ])
        XCTAssertTrue(page.validate().contains { $0.code == "D8b" })
    }

    func testCrossBoundaryReferenceIsWarningOnly() {
        let page = EDSSettingPage(id: "p", sections: [
            EDSSettingSection(
                id: "stagedA",
                items: [
                    EDSSettingItem(id: "a", title: "A", control: .toggle(.stored(CondKeys.advanced))),
                ],
                commit: .staged(scope: .section)
            ),
            EDSSettingSection(
                id: "stagedB",
                items: [
                    EDSSettingItem(
                        id: "b",
                        title: "B",
                        control: .text(.stored(CondKeys.note), placeholder: nil, kind: .plain),
                        visibility: .shownWhen(.equals(CondKeys.advanced, true))
                    ),
                ],
                commit: .staged(scope: .section)
            ),
        ])
        let issues = page.validate()
        let d8c = issues.first { $0.code == "D8c" }
        XCTAssertEqual(d8c?.severity, .warning)
        XCTAssertFalse(issues.contains { $0.severity == .error })
    }
}
