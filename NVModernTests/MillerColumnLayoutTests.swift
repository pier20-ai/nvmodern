import XCTest
@testable import nvModern

final class MillerColumnLayoutTests: XCTestCase {
    private func layout(count: Int, active: Int, width: CGFloat) -> MillerColumnLayout {
        MillerColumnLayout.make(
            columnCount: count,
            activeColumn: active,
            availableWidth: width,
            minimumColumnWidth: 240
        )
    }

    func testColumnsThatFitAreAllShownAtMinimumWidth() {
        let result = layout(count: 2, active: 1, width: 900)

        XCTAssertEqual(result.visibleRange, 0..<2)
        XCTAssertEqual(result.columnWidth, 240)
    }

    func testOverflowShowsTheLastColumnsStretchedToFill() {
        // 900pt holds three 240pt columns plus two dividers.
        let result = layout(count: 6, active: 5, width: 900)

        XCTAssertEqual(result.visibleRange, 3..<6)
        XCTAssertEqual(result.occupiedWidth, 900, accuracy: 0.001)
    }

    func testMovingLeftPastTheVisibleColumnsMakesTheActiveColumnFirst() {
        let result = layout(count: 6, active: 1, width: 900)

        XCTAssertEqual(result.visibleRange, 1..<4)
    }

    func testActiveColumnInsideTheTrailingWindowKeepsTheLastColumnsVisible() {
        let result = layout(count: 6, active: 4, width: 900)

        XCTAssertEqual(result.visibleRange, 3..<6)
    }

    func testExactFitDoesNotStretch() {
        let result = layout(count: 3, active: 2, width: 722)

        XCTAssertEqual(result.visibleRange, 0..<3)
        XCTAssertEqual(result.columnWidth, 240)
    }

    func testNarrowViewportStillShowsOneWholeColumn() {
        let result = layout(count: 4, active: 3, width: 180)

        XCTAssertEqual(result.visibleRange, 3..<4)
        XCTAssertEqual(result.columnWidth, 240)
    }

    func testNoColumns() {
        XCTAssertEqual(layout(count: 0, active: 0, width: 900).visibleCount, 0)
    }
}
