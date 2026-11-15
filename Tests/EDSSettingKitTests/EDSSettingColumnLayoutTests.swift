import XCTest
@testable import EDSSettingKit

final class EDSSettingColumnLayoutTests: XCTestCase {

    func testEmptyReturnsNoRanges() {
        XCTAssertTrue(EDSSettingColumnLayout.split(count: 0, columns: 2).isEmpty)
    }

    func testSingleColumnReturnsWholeRange() {
        XCTAssertEqual(EDSSettingColumnLayout.split(count: 5, columns: 1), [0..<5])
    }

    func testOneSectionNeverSplits() {
        XCTAssertEqual(EDSSettingColumnLayout.split(count: 1, columns: 2), [0..<1])
    }

    func testEvenSplit() {
        XCTAssertEqual(EDSSettingColumnLayout.split(count: 4, columns: 2), [0..<2, 2..<4])
    }

    func testOddSplitPrefersFirstColumn() {
        XCTAssertEqual(EDSSettingColumnLayout.split(count: 7, columns: 2), [0..<4, 4..<7])
    }

    func testThreeColumnsDistributeRemainder() {
        XCTAssertEqual(
            EDSSettingColumnLayout.split(count: 5, columns: 3),
            [0..<2, 2..<4, 4..<5]
        )
    }

    func testColumnsClampedToCount() {
        XCTAssertEqual(EDSSettingColumnLayout.split(count: 2, columns: 5), [0..<1, 1..<2])
    }
}
