import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// IdleToolSpecTests
// =================
// The tools in the pill on row 1 of the idle Khmer keyboard.

final class IdleToolSpecTests: XCTestCase {

    // The globe leads the pill: the keyboard switch lives here, not in the key rows.
    func test_tools_areGlobeAppearanceSettingsSavedWords_inThatOrder() {
        XCTAssertEqual(IdleToolSpec.tools(voice: false), [.globe, .appearance, .settings, .savedWords])
        XCTAssertEqual(IdleToolSpec.tools(voice: true), [.globe, .appearance, .settings, .savedWords, .voice])
    }

    func test_appearanceSymbol_followsTheSavedLook() {
        XCTAssertEqual(IdleToolSpec.symbolName(.appearance, appearance: .system), "circle.lefthalf.filled")
        XCTAssertEqual(IdleToolSpec.symbolName(.appearance, appearance: .light), "sun.max")
        XCTAssertEqual(IdleToolSpec.symbolName(.appearance, appearance: .dark), "moon")
    }

    func test_settingsAndSavedWordsSymbols_ignoreTheLook() {
        for appearance in [KeyboardAppearance.system, .light, .dark] {
            XCTAssertEqual(IdleToolSpec.symbolName(.settings, appearance: appearance), "gearshape")
            XCTAssertEqual(IdleToolSpec.symbolName(.savedWords, appearance: appearance), "pencil")
            XCTAssertEqual(IdleToolSpec.symbolName(.globe, appearance: appearance), "globe")
        }
    }

    func test_everySymbolIsAnSFSymbolTheSystemKnows() {
        for tool in IdleTool.allCases {
            for appearance in [KeyboardAppearance.system, .light, .dark] {
                let name = IdleToolSpec.symbolName(tool, appearance: appearance)
                XCTAssertNotNil(UIImage(systemName: name), "\(name) is a system symbol")
            }
        }
    }

    // The strings the app already ships.
    func test_accessibilityLabels_areTheShippedKhmerStrings() {
        XCTAssertEqual(IdleToolSpec.tools(voice: true).map(IdleToolSpec.accessibilityLabel),
                       ["Next Keyboard", "រូបរាង", "ការកំណត់", "ពាក្យរក្សាទុក", VoiceCopy.start])
    }
}
