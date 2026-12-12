import XCTest
@testable import KhmerIMEKeyboard

// English mode Shift: one tap capitalises the next letter, a quick double tap
// locks capitals, and any tap while on turns it off. Mirrors Android ShiftLatchTest.
final class ShiftLatchTests: XCTestCase {

    func test_startsOff() {
        XCTAssertEqual(ShiftLatch().state, .off)
    }

    func test_oneTapCapitalisesOnlyTheNextLetter() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        XCTAssertEqual(shift.state, .once)
        shift.letterTyped()
        XCTAssertEqual(shift.state, .off)
    }

    func test_quickDoubleTapLocksCapitals() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        shift.tap(now: ShiftLatch.doubleTapInterval)
        XCTAssertEqual(shift.state, .locked)
        shift.letterTyped()
        shift.letterTyped()
        XCTAssertEqual(shift.state, .locked)
    }

    func test_slowSecondTapTurnsShiftOff() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        shift.tap(now: ShiftLatch.doubleTapInterval + 0.001)
        XCTAssertEqual(shift.state, .off)
    }

    func test_tapWhileLockedTurnsShiftOff() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        shift.tap(now: 0.1)
        shift.tap(now: 2)
        XCTAssertEqual(shift.state, .off)
    }

    func test_tapAfterLockReleasedStartsFreshOneShot() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        shift.tap(now: 0.1)   // locked
        shift.tap(now: 2)     // off
        shift.tap(now: 2.1)   // a quick tap after "off" is a new one-shot, not a lock
        XCTAssertEqual(shift.state, .once)
    }

    func test_resetTurnsShiftOff() {
        let shift = ShiftLatch()
        shift.tap(now: 0)
        shift.tap(now: 0.1)
        shift.reset()
        XCTAssertEqual(shift.state, .off)
    }

    func test_applyUppercasesOnlyWhileOn() {
        let shift = ShiftLatch()
        XCTAssertEqual(shift.apply("a"), "a")
        shift.tap(now: 0)
        XCTAssertEqual(shift.apply("a"), "A")
    }
}
