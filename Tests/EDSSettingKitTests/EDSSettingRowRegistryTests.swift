import XCTest
import SwiftUI
@testable import EDSSettingKit

@MainActor
final class EDSSettingRowRegistryTests: XCTestCase {

    private let page = EDSSettingPage(id: "registry", sections: [
        EDSSettingSection(id: "s", items: [
            EDSSettingItem(
                id: "customRow",
                title: "自定义",
                control: .custom(id: "demo")
            ),
            EDSSettingItem(
                id: "toggle",
                title: "开关",
                control: .toggle(.stored(EDSSettingKey("registry.toggle", default: false)))
            ),
        ])
    ])

    private func makeSession() -> EDSSettingSession {
        EDSSettingSession(page: page, store: EDSInMemoryStore())
    }

    private func customItem() -> EDSSettingItem {
        page.sections[0].items[0]
    }

    func testEmptyRegistryReturnsNil() {
        let registry = EDSSettingRowRegistry()
        XCTAssertTrue(registry.isEmpty)
        XCTAssertNil(registry.view(for: customItem(), session: makeSession()))
    }

    func testRegisteredRowResolves() {
        var registry = EDSSettingRowRegistry()
        registry.register(id: "demo") { _, _ in
            Text(verbatim: "custom")
        }
        XCTAssertTrue(registry.contains(id: "demo"))
        XCTAssertNotNil(registry.view(for: customItem(), session: makeSession()))
    }

    func testNonCustomItemDoesNotResolve() {
        var registry = EDSSettingRowRegistry()
        registry.register(id: "demo") { _, _ in Text(verbatim: "custom") }
        let toggle = page.sections[0].items[1]
        XCTAssertNil(registry.view(for: toggle, session: makeSession()))
    }

    func testLastRegistrationWins() {
        final class Box { var value: String = "" }
        let box = Box()

        var registry = EDSSettingRowRegistry()
        registry.register(id: "demo") { _, _ in
            box.value = "first"
            return Text(verbatim: "first")
        }
        registry.register(id: "demo") { _, _ in
            box.value = "second"
            return Text(verbatim: "second")
        }

        _ = registry.view(for: customItem(), session: makeSession())
        XCTAssertEqual(box.value, "second")
    }
}
