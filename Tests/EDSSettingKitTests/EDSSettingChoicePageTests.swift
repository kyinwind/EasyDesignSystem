import XCTest
import SwiftUI
@testable import EDSSettingKit

// MARK: - 搜索

final class EDSSettingOptionSearchTests: XCTestCase {

    private let options: [EDSSettingOption] = [
        EDSSettingOption(value: "xiaoxiao", title: .string("晓晓 · 女声"), keywords: ["xiaoxiao"]),
        EDSSettingOption(value: "yunxi", title: .string("云希 · 男声"), keywords: ["yunxi"]),
        EDSSettingOption(value: "alpha", title: .key(LocalizedStringKey("voice.alpha")), keywords: ["alpha", "第一"]),
    ]

    func testEmptyQueryReturnsAll() {
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "").count, 3)
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "   ").count, 3)
    }

    func testMatchesTitleCaseInsensitively() {
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "女声").map(\.value), ["xiaoxiao"])
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "YUNXI").map(\.value), ["yunxi"])
    }

    func testMatchesKeywords() {
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "第一").map(\.value), ["alpha"])
    }

    func testKeyTitleIsSearchableThroughKeywords() {
        XCTAssertEqual(EDSSettingOptionSearch.filter(options, query: "alp").map(\.value), ["alpha"])
    }

    func testNoMatch() {
        XCTAssertTrue(EDSSettingOptionSearch.filter(options, query: "不存在").isEmpty)
    }
}

// MARK: - 导航栈需求检测

final class EDSSettingNavigationRequirementTests: XCTestCase {

    private let key = EDSSettingKey("nav.voice", default: "a")

    private func page(style: EDSChoiceStyle) -> EDSSettingPage {
        EDSSettingPage(id: "nav", sections: [
            EDSSettingSection(id: "s", items: [
                EDSSettingItem(
                    id: "voice",
                    title: "音色",
                    control: .choice(.stored(key), style: style, options: [
                        EDSSettingOption(value: "a", title: .string("A")),
                    ])
                ),
            ])
        ])
    }

    func testPageStyleRequiresNavigationStack() {
        XCTAssertTrue(page(style: .page).requiresNavigationStack)
    }

    func testMenuStyleDoesNotRequireNavigationStack() {
        XCTAssertFalse(page(style: .menu).requiresNavigationStack)
        XCTAssertFalse(page(style: .segmented).requiresNavigationStack)
    }
}

// MARK: - 子页面写入草稿

@MainActor
final class EDSSettingChoicePageDraftTests: XCTestCase {

    private let key = EDSSettingKey("nav.voice", default: "a")

    func testPageSelectionWritesSameSourceInStagedBoundary() throws {
        let page = EDSSettingPage(id: "nav", sections: [
            EDSSettingSection(
                id: "s",
                items: [
                    EDSSettingItem(
                        id: "voice",
                        title: "音色",
                        control: .choice(.stored(key), style: .page, options: [
                            EDSSettingOption(value: "a", title: .string("A")),
                            EDSSettingOption(value: "b", title: .string("B")),
                        ])
                    ),
                ],
                commit: .staged(scope: .section)
            )
        ])
        let store = EDSInMemoryStore()
        let session = EDSSettingSession(page: page, store: store)

        // 子页写的是同一个 source；暂存模式下落到草稿，返回父页即可见。
        try session.set("b", for: .stored(key))

        XCTAssertEqual(try session.value(for: key), "b")
        XCTAssertNil(store.snapshot[key.address], "暂存模式不应直接写库")
        XCTAssertTrue(session.dirtyTargets.contains(.section("s")))

        try session.apply(.section("s"))
        XCTAssertEqual(store.snapshot[key.address], .string("b"))
    }
}
