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

    // ◐ cycles follow phone, light, dark, and back.
    func test_next_cyclesSystemLightDark() {
        XCTAssertEqual(KeyboardAppearance.system.next, .light)
        XCTAssertEqual(KeyboardAppearance.light.next, .dark)
        XCTAssertEqual(KeyboardAppearance.dark.next, .system)
    }

    // The ◐ tap writes the next look to the same key and value the app's Settings reads.
    func test_appearanceTool_savesTheNextChoice() {
        let prefs = KeyboardAppearancePreference(defaults: defaults)
        let controller = KeyboardViewController()
        controller.appearancePreference = prefs
        controller.loadViewIfNeeded()

        controller.idleToolTapped(.appearance)
        XCTAssertEqual(prefs.appearance, .light)
        XCTAssertEqual(defaults.string(forKey: "keyboard_appearance"), "light")
        controller.idleToolTapped(.appearance)
        XCTAssertEqual(prefs.appearance, .dark)
        controller.idleToolTapped(.appearance)
        XCTAssertEqual(prefs.appearance, .system)
    }

    // The tap cycles from the stored choice, not from a value the controller read earlier.
    func test_appearanceTool_cyclesFromTheStoredChoice() {
        let prefs = KeyboardAppearancePreference(defaults: defaults)
        prefs.set(.dark)
        let controller = KeyboardViewController()
        controller.appearancePreference = prefs
        controller.loadViewIfNeeded()

        controller.idleToolTapped(.appearance)
        XCTAssertEqual(prefs.appearance, .system)
        XCTAssertEqual(controller.overrideUserInterfaceStyle, .unspecified)
    }

    // The look switches in place: the view takes the new style and backdrop at once.
    func test_appearanceTool_appliesTheLookAtOnce() {
        let controller = KeyboardViewController()
        controller.appearancePreference = KeyboardAppearancePreference(defaults: defaults)
        controller.loadViewIfNeeded()

        controller.idleToolTapped(.appearance)
        XCTAssertEqual(controller.overrideUserInterfaceStyle, .light)
        XCTAssertEqual(controller.view.backgroundColor, KeyboardAppearance.light.backdropColor)
        controller.idleToolTapped(.appearance)
        XCTAssertEqual(controller.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(controller.view.backgroundColor, KeyboardAppearance.dark.backdropColor)
        controller.idleToolTapped(.appearance)
        XCTAssertEqual(controller.overrideUserInterfaceStyle, .unspecified)
        XCTAssertEqual(controller.view.backgroundColor, .clear)
    }

    // Android's rebuild lost its bottom spacing after ◐; iOS switches in place, so the height holds.
    func test_appearanceTool_keepsTheKeyboardHeight() {
        let controller = KeyboardViewController()
        controller.appearancePreference = KeyboardAppearancePreference(defaults: defaults)
        controller.loadViewIfNeeded()
        // Show the keyboard: focusIn's first render lays the idle chrome in above the keys.
        let keysOnly = controller.keyboardHeightConstant ?? 0
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        XCTAssertGreaterThan(controller.keyboardHeightConstant ?? 0, keysOnly)
        controller.view.layoutIfNeeded()
        let before = controller.keyboardHeightConstant
        XCTAssertNotNil(before)

        for _ in 0..<3 { controller.idleToolTapped(.appearance) }
        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.keyboardHeightConstant, before)
        XCTAssertEqual(controller.appearancePreference.appearance, .system)
    }
}
