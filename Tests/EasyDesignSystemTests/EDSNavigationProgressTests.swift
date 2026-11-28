import XCTest
@testable import EasyDesignSystem

final class EDSNavigationProgressTests: XCTestCase {
    @MainActor
    func testProgressNormalization() {
        XCTAssertNil(EDSProgressStatusBar.normalizedFraction(nil))
        XCTAssertNil(EDSProgressStatusBar.normalizedFraction(.nan))
        XCTAssertNil(EDSProgressStatusBar.normalizedFraction(.infinity))
        XCTAssertEqual(EDSProgressStatusBar.normalizedFraction(-0.2), 0)
        XCTAssertEqual(EDSProgressStatusBar.normalizedFraction(0.42), 0.42)
        XCTAssertEqual(EDSProgressStatusBar.normalizedFraction(1.2), 1)
    }

    func testBreadcrumbDefaults() {
        let item = EDSBreadcrumbItem(id: "home", title: "Home")
        XCTAssertEqual(item.id, "home")
        XCTAssertEqual(item.title, "Home")
        XCTAssertFalse(item.isCurrent)
        XCTAssertTrue(item.isEnabled)
        XCTAssertNil(item.action)
    }
}
