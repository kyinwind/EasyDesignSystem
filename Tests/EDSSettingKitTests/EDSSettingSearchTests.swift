import XCTest
import SwiftUI
@testable import EDSSettingKit

final class EDSSettingSearchTests: XCTestCase {

    private func page() -> EDSSettingPage {
        EDSSettingPage(id: "search", sections: [
            EDSSettingSection(id: "general", items: [
                EDSSettingItem(
                    id: "autoUpdate",
                    title: .string("自动更新"),
                    subtitle: .string("启动后检查新版本"),
                    control: .toggle(.stored(EDSSettingKey("search.autoUpdate", default: true)))
                ),
                EDSSettingItem(
                    id: "language",
                    title: .key(LocalizedStringKey("settings.language")),
                    control: .choice(.stored(EDSSettingKey("search.language", default: "system")), style: .menu, options: [])
                ),
            ]),
            EDSSettingSection(id: "advanced", items: [
                EDSSettingItem(
                    id: "voice",
                    title: .string("音色"),
                    control: .text(.stored(EDSSettingKey("search.voice", default: "")), placeholder: nil, kind: .plain)
                ),
            ]),
        ])
    }

    func testEmptyQueryReturnsNoHits() {
        XCTAssertTrue(EDSSettingSearch.hits(page: page(), query: "").isEmpty)
        XCTAssertTrue(EDSSettingSearch.hits(page: page(), query: "   ").isEmpty)
    }

    func testMatchesTitleAndSubtitleCaseInsensitively() {
        XCTAssertEqual(EDSSettingSearch.hits(page: page(), query: "更新").map(\.itemID), ["autoUpdate"])
        XCTAssertEqual(EDSSettingSearch.hits(page: page(), query: "新版本").map(\.itemID), ["autoUpdate"])
    }

    func testMatchesItemID() {
        XCTAssertEqual(EDSSettingSearch.hits(page: page(), query: "voice").map(\.itemID), ["voice"])
        XCTAssertEqual(EDSSettingSearch.hits(page: page(), query: "VOICE").map(\.itemID), ["voice"])
    }

    func testKeyTitleIsNotSearchableButIDIs() {
        let hits = EDSSettingSearch.hits(page: page(), query: "settings.language")
        XCTAssertTrue(hits.isEmpty, ".key 文案拿不到明文，不能按文案搜")
        XCTAssertEqual(EDSSettingSearch.hits(page: page(), query: "language").map(\.itemID), ["language"])
    }

    func testItemIDsHelper() {
        XCTAssertEqual(
            EDSSettingSearch.itemIDs(page: page(), query: "音"),
            Set(["voice"])
        )
    }
}
