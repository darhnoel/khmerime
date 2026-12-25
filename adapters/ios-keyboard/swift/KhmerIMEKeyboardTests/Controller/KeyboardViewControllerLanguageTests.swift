import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// EN stays on, and lit, when the keyboard hides and comes back or another controller takes over.
final class KeyboardViewControllerLanguageTests: XCTestCase {

    override func setUp() {
        super.setUp()
        KeyboardViewController.languageMode.isEnglish = false
    }

    override func tearDown() {
        KeyboardViewController.languageMode.isEnglish = false
        super.tearDown()
    }

    private func makeController() -> KeyboardViewController {
        let controller = KeyboardViewController()
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        return controller
    }

    private func enKeysLit(in controller: KeyboardViewController) -> [Bool] {
        controller.view.allDescendants(tag: KeyboardViewController.enKeyTag)
            .compactMap { ($0 as? GlassKeyButton)?.isGlassActive }
    }

    private func pressEN(in controller: KeyboardViewController) {
        controller.perform(NSSelectorFromString("toggleEnglishTapped"))
    }

    func test_en_isLitWhenTheKeyboardReopens() {
        let controller = makeController()
        pressEN(in: controller)
        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)

        controller.viewWillAppear(false)
        controller.viewDidAppear(false)

        let lit = enKeysLit(in: controller)
        XCTAssertFalse(lit.isEmpty)
        XCTAssertTrue(lit.allSatisfy { $0 })
    }

    func test_en_isLitInTheNextController() {
        pressEN(in: makeController())

        let lit = enKeysLit(in: makeController())

        XCTAssertFalse(lit.isEmpty)
        XCTAssertTrue(lit.allSatisfy { $0 })
    }

    func test_en_isUnlitWhenItWasTurnedOff() {
        let first = makeController()
        pressEN(in: first)
        pressEN(in: first)

        XCTAssertTrue(enKeysLit(in: makeController()).allSatisfy { !$0 })
    }
}
