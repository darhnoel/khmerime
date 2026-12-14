import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// IdleToolSpecTests
// =================
// The three tools in the pill on row 1 of the idle Khmer keyboard.

final class IdleToolSpecTests: XCTestCase {

    func test_tools_areAppearanceSettingsSavedWords_inThatOrder() {
        XCTAssertEqual(IdleToolSpec.tools, [.appearance, .settings, .savedWords])
        XCTAssertEqual(IdleTool.allCases, IdleToolSpec.tools)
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
        }
    }

    func test_everySymbolIsAnSFSymbolTheSystemKnows() {
        for tool in IdleToolSpec.tools {
            for appearance in [KeyboardAppearance.system, .light, .dark] {
                let name = IdleToolSpec.symbolName(tool, appearance: appearance)
                XCTAssertNotNil(UIImage(systemName: name), "\(name) is a system symbol")
            }
        }
    }

    // The strings the app already ships.
    func test_accessibilityLabels_areTheShippedKhmerStrings() {
        XCTAssertEqual(IdleToolSpec.tools.map(IdleToolSpec.accessibilityLabel), ["រូបរាង", "ការកំណត់", "ពាក្យរក្សាទុក"])
    }
}
