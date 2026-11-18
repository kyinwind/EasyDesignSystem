import XCTest
@testable import EasyDesignSystem

final class EDSFontScaleTests: XCTestCase {
  func testDefaultsMatchBodySize() {
    let scale = EDSFontScale.body
    XCTAssertEqual(scale.defaultSize, 13)
    XCTAssertEqual(scale.minimumSize, 11)
    XCTAssertEqual(scale.maximumSize, 40)
    XCTAssertEqual(scale.step, 1)
  }

  func testClampKeepsSizeInsideRange() {
    let scale = EDSFontScale.body
    XCTAssertEqual(scale.clamp(5), 11)
    XCTAssertEqual(scale.clamp(13), 13)
    XCTAssertEqual(scale.clamp(100), 40)
  }

  func testIncreaseStopsAtMaximum() {
    let scale = EDSFontScale.body
    XCTAssertEqual(scale.increased(39), 40)
    XCTAssertEqual(scale.increased(40), 40)
  }

  func testDecreaseStopsAtMinimum() {
    let scale = EDSFontScale.body
    XCTAssertEqual(scale.decreased(12), 11)
    XCTAssertEqual(scale.decreased(11), 11)
  }

  func testInvertedRangeFallsBackToDefault() {
    let scale = EDSFontScale(defaultSize: 13, minimumSize: 40, maximumSize: 11, step: 1)
    XCTAssertEqual(scale.clamp(20), 13)
  }

  @MainActor
  func testControllerTransitions() {
    let controller = EDSFontZoomController(scale: .body)
    XCTAssertEqual(controller.fontSize, 13)

    controller.increase()
    XCTAssertEqual(controller.fontSize, 14)

    controller.decrease()
    controller.decrease()
    XCTAssertEqual(controller.fontSize, 12)

    controller.reset()
    XCTAssertEqual(controller.fontSize, 13)
  }

  @MainActor
  func testControllerNeverExceedsBounds() {
    let controller = EDSFontZoomController(scale: .body)
    for _ in 0..<50 { controller.increase() }
    XCTAssertEqual(controller.fontSize, 40)

    for _ in 0..<50 { controller.decrease() }
    XCTAssertEqual(controller.fontSize, 11)
  }

  @MainActor
  func testControllerReportsChangesOnlyWhenSizeChanges() {
    let controller = EDSFontZoomController(scale: .body)
    var changes: [CGFloat] = []
    controller.onChange = { changes.append($0) }

    controller.setFontSize(13)
    XCTAssertTrue(changes.isEmpty)

    controller.setFontSize(20)
    controller.setFontSize(20)
    XCTAssertEqual(changes, [20])
  }
}
