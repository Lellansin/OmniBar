import XCTest
@testable import OmniBarCore

final class WindowGeometryTests: XCTestCase {
    private let largeScreen = CGRect(x: -951, y: 0, width: 3440, height: 1410)
    private let smallScreen = CGRect(x: 0, y: 0, width: 1512, height: 949)

    func testLargeHalfScreenMovesToSmallScreenAsFullscreen() {
        let largeLeftHalf = CGRect(x: largeScreen.minX, y: largeScreen.minY, width: 1720, height: 1410)
        let moved = WindowGeometry.frameForDisplayMove(
            current: largeLeftHalf,
            sourceVisible: largeScreen,
            targetVisible: smallScreen
        )
        XCTAssertEqual(moved, smallScreen)
    }

    func testSmallFullscreenMovesToLargeScreenCenteredPreservingSize() {
        let moved = WindowGeometry.frameForDisplayMove(
            current: smallScreen,
            sourceVisible: smallScreen,
            targetVisible: largeScreen
        )
        XCTAssertEqual(moved.width, smallScreen.width)
        XCTAssertEqual(moved.height, smallScreen.height)
        XCTAssertEqual(moved.midX, largeScreen.midX, accuracy: 1)
        XCTAssertEqual(moved.midY, largeScreen.midY, accuracy: 1)
    }

    func testPingPongBetweenLargeAndSmallDoesNotShrink() {
        let largeLeftHalf = CGRect(x: largeScreen.minX, y: largeScreen.minY, width: 1720, height: 1410)
        let step1 = WindowGeometry.frameForDisplayMove(
            current: largeLeftHalf,
            sourceVisible: largeScreen,
            targetVisible: smallScreen
        )
        XCTAssertEqual(step1, smallScreen)

        let step2 = WindowGeometry.frameForDisplayMove(
            current: step1,
            sourceVisible: smallScreen,
            targetVisible: largeScreen
        )
        XCTAssertEqual(step2.size, smallScreen.size)

        let step3 = WindowGeometry.frameForDisplayMove(
            current: step2,
            sourceVisible: largeScreen,
            targetVisible: smallScreen
        )
        XCTAssertEqual(step3, smallScreen)
    }

    func testSmallerWindowPreservesExactSizeAcrossDisplays() {
        let compact = CGRect(x: largeScreen.minX + 200, y: 100, width: 1000, height: 700)
        let toSmall = WindowGeometry.frameForDisplayMove(
            current: compact,
            sourceVisible: largeScreen,
            targetVisible: smallScreen
        )
        XCTAssertEqual(toSmall.size, CGSize(width: 1000, height: 700))

        let backToLarge = WindowGeometry.frameForDisplayMove(
            current: toSmall,
            sourceVisible: smallScreen,
            targetVisible: largeScreen
        )
        XCTAssertEqual(backToLarge.size, CGSize(width: 1000, height: 700))
    }
}
