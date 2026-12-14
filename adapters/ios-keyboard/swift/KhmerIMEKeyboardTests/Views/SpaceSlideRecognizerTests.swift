import XCTest
@testable import KhmerIMEKeyboard

final class SpaceSlideRecognizerTests: XCTestCase {

    func test_insideTheDeadZoneStaysATap() {
        XCTAssertFalse(SpaceSlideRecognizer.shouldBegin(dx: 0, deadZone: 12))
        XCTAssertFalse(SpaceSlideRecognizer.shouldBegin(dx: 11, deadZone: 12))
        XCTAssertFalse(SpaceSlideRecognizer.shouldBegin(dx: -11, deadZone: 12))
    }

    func test_exactlyTheDeadZoneStaysATap() {
        XCTAssertFalse(SpaceSlideRecognizer.shouldBegin(dx: 12, deadZone: 12))
        XCTAssertFalse(SpaceSlideRecognizer.shouldBegin(dx: -12, deadZone: 12))
    }

    func test_pastTheDeadZoneBeginsInEitherDirection() {
        XCTAssertTrue(SpaceSlideRecognizer.shouldBegin(dx: 13, deadZone: 12))
        XCTAssertTrue(SpaceSlideRecognizer.shouldBegin(dx: -13, deadZone: 12))
    }
}
