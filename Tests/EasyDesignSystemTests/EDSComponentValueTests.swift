import XCTest
@testable import EasyDesignSystem

final class EDSComponentValueTests: XCTestCase {
    func testProgressNormalization() {
        XCTAssertEqual(EDSCircularProgress.normalized(-1), 0)
        XCTAssertEqual(EDSCircularProgress.normalized(0.34), 0.34)
        XCTAssertEqual(EDSCircularProgress.normalized(2), 1)
        XCTAssertEqual(EDSCircularProgress.normalized(.nan), 0)
    }

    func testQuantizationAndBounds() {
        let scale = EDSValueScale(range: 100...500, step: 10)
        XCTAssertEqual(scale.normalized(255), 260)
        XCTAssertEqual(scale.normalized(10), 100)
        XCTAssertEqual(scale.normalized(999), 500)
        XCTAssertEqual(scale.fraction(300), 0.5)
    }

    func testFractionalAndPartialEndpoint() {
        let scale = EDSValueScale(range: 0.5...1.05, step: 0.1)
        XCTAssertEqual(scale.normalized(0.76), 0.8, accuracy: 1e-9)
        XCTAssertEqual(scale.advanced(1, by: 1), 1.05, accuracy: 1e-9)
        XCTAssertEqual(scale.advanced(1.05, by: -1), 1, accuracy: 1e-9)
    }

    func testRulerMajorTicksStayAnchored() {
        let scale = EDSValueScale(range: 100...500, step: 10)
        let first = scale.visibleTicks(around: 250, radius: 8, majorInterval: 5)
        let second = scale.visibleTicks(around: 260, radius: 8, majorInterval: 5)
        XCTAssertTrue(first.contains { $0.value == 250 && $0.major })
        XCTAssertTrue(second.contains { $0.value == 250 && $0.major })
        XCTAssertTrue(second.contains { $0.value == 260 && !$0.major })
    }

    func testRulerIncludesPartialEndpoint() {
        let scale = EDSValueScale(range: 0...105, step: 10)
        let ticks = scale.visibleTicks(around: 105, radius: 4, majorInterval: 5)
        XCTAssertTrue(ticks.contains { $0.value == 100 && $0.major })
        XCTAssertTrue(ticks.contains { $0.value == 105 && $0.major })
    }

    func testRulerPresets() {
        XCTAssertEqual(EDSRulerConfiguration.standard.boundsPlacement, .bottom)
        XCTAssertEqual(EDSRulerConfiguration.compact.boundsPlacement, .top)
        XCTAssertFalse(EDSRulerConfiguration.minimal.showsValue)
        XCTAssertFalse(EDSRulerConfiguration.minimal.showsStepButtons)
        XCTAssertEqual(EDSRulerConfiguration.minimal.boundsPlacement, .hidden)
    }

    func testInvalidStepAndNonfiniteValue() {
        XCTAssertFalse(EDSValueScale(range: 0...1, step: 0).isValid)
        XCTAssertEqual(EDSValueScale(range: 100...500, step: 10).normalized(.nan), 100)
    }
}
