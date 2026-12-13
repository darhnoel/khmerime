import XCTest
@testable import KhmerIMEKeyboard

final class SpaceSlideTrackerTests: XCTestCase {

    private func tracker() -> SpaceSlideTracker {
        SpaceSlideTracker(deadZone: 12, step: 10)
    }

    func test_insideTheDeadZoneIsATap() {
        var t = tracker()
        t.down(x: 100)
        XCTAssertEqual(t.move(x: 111), 0)
        XCTAssertFalse(t.isSliding)
    }

    func test_stepsCountFromWhereTheSlideStarted() {
        var t = tracker()
        t.down(x: 100)
        XCTAssertEqual(t.move(x: 113), 0)
        XCTAssertTrue(t.isSliding)
        XCTAssertEqual(t.move(x: 123), 1)
        XCTAssertEqual(t.move(x: 144), 2)
        XCTAssertEqual(t.move(x: 103), -4)
    }

    func test_slidingLeft() {
        var t = tracker()
        t.down(x: 100)
        _ = t.move(x: 87)
        XCTAssertEqual(t.move(x: 77), -1)
    }

    func test_upResets() {
        var t = tracker()
        t.down(x: 100)
        _ = t.move(x: 130)
        t.up()
        t.down(x: 0)
        XCTAssertFalse(t.isSliding)
        XCTAssertEqual(t.move(x: 5), 0)
    }
}
