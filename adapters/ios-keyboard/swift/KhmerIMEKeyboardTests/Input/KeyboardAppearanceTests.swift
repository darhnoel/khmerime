import XCTest
@testable import KhmerIMEKeyboard

// The keyboard's light/dark choice: follow the phone (default), always light, always dark.
// Real UserDefaults on a throwaway suite, as SmartModeTests does.
final class KeyboardAppearanceTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "test.appearance.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_defaultsToFollowingThePhone() {
        let prefs = KeyboardAppearancePreference(defaults: defaults)
        XCTAssertEqual(prefs.appearance, .system)
        XCTAssertEqual(prefs.appearance.interfaceStyle, .unspecified)
    }

    func test_roundTripsEachChoice() {
        let prefs = KeyboardAppearancePreference(defaults: defaults)
        prefs.set(.dark)
        XCTAssertEqual(prefs.appearance, .dark)
        prefs.set(.light)
        XCTAssertEqual(prefs.appearance, .light)
    }

    func test_unknownStoredValueFollowsThePhone() {
        defaults.set("sepia", forKey: "keyboard_appearance")
        XCTAssertEqual(KeyboardAppearancePreference(defaults: defaults).appearance, .system)
    }

    func test_lightAndDarkMapToFixedStyles() {
        XCTAssertEqual(KeyboardAppearance.light.interfaceStyle, .light)
        XCTAssertEqual(KeyboardAppearance.dark.interfaceStyle, .dark)
    }

    // iOS draws the backdrop behind the keyboard from the host app's appearance, so a fixed
    // choice paints its own; follow-phone keeps the system backdrop.
    func test_fixedChoicesPaintTheirOwnBackdrop() {
        XCTAssertNil(KeyboardAppearance.system.backdropColor)
        XCTAssertEqual(KeyboardAppearance.light.backdropColor, GlassColorSpec.keyboardBackground(isDark: false))
        XCTAssertEqual(KeyboardAppearance.dark.backdropColor, GlassColorSpec.keyboardBackground(isDark: true))
    }
}
