import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// The emoji panel in the running keyboard: ☺ opens it over the keys, the search bar swaps in the
// letter keys, ‹ and ☺ come back, ABC and hiding the keyboard close it.
final class KeyboardViewControllerEmojiTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "test.emoji-controller.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func makeController() -> KeyboardViewController {
        let controller = KeyboardViewController()
        controller.appearancePreference = KeyboardAppearancePreference(defaults: defaults)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        return controller
    }

    private func visible<T: UIView>(_ type: T.Type, in controller: KeyboardViewController) -> [T] {
        controller.view.allDescendants(ofType: type).filter { view in
            var current: UIView? = view
            while let v = current {
                if v.isHidden { return false }
                current = v.superview
            }
            return true
        }
    }

    // The letter layer: the key area holding the Q key.
    private func lettersVisible(in controller: KeyboardViewController) -> Bool {
        visible(KeyAreaView.self, in: controller).contains { layer in
            layer.allDescendants(ofType: GlassKeyButton.self).contains { $0.title(for: .normal) == "Q" }
        }
    }

    func test_emojiPanelIsBuiltOnTheFirstEmojiTap() {
        let controller = makeController()
        XCTAssertTrue(controller.view.allDescendants(ofType: EmojiPanelView.self).isEmpty)
        controller.emojiTapped()
        XCTAssertEqual(controller.view.allDescendants(ofType: EmojiPanelView.self).count, 1)
        controller.emojiTapped()
        XCTAssertEqual(controller.view.allDescendants(ofType: EmojiPanelView.self).count, 1)
    }

    func test_emojiKey_opensThePanelOverTheKeys() {
        let controller = makeController()
        controller.emojiTapped()

        XCTAssertEqual(controller.emojiMode, .panel)
        XCTAssertEqual(visible(EmojiPanelView.self, in: controller).count, 1)
        XCTAssertEqual(visible(EmojiSearchBarView.self, in: controller).count, 1)
        XCTAssertTrue(visible(EmojiSearchFieldView.self, in: controller).isEmpty)
        XCTAssertTrue(visible(KeyAreaView.self, in: controller).isEmpty, "the grid covers the key layers")
    }

    func test_searchBar_opensSearchWithTheLetterKeys() {
        let controller = makeController()
        controller.emojiTapped()
        visible(EmojiSearchBarView.self, in: controller).first?.onTap?()

        XCTAssertEqual(controller.emojiMode, .search)
        XCTAssertTrue(lettersVisible(in: controller))
        XCTAssertEqual(visible(EmojiSearchFieldView.self, in: controller).count, 1)
        XCTAssertTrue(visible(EmojiPanelView.self, in: controller).isEmpty)
        XCTAssertTrue(visible(EmojiSearchBarView.self, in: controller).isEmpty)
    }

    func test_back_returnsToThePanel() {
        let controller = makeController()
        controller.emojiTapped()
        visible(EmojiSearchBarView.self, in: controller).first?.onTap?()
        visible(EmojiSearchFieldView.self, in: controller).first?.backButton.sendActions(for: .touchUpInside)

        XCTAssertEqual(controller.emojiMode, .panel)
        XCTAssertEqual(visible(EmojiPanelView.self, in: controller).count, 1)
        XCTAssertFalse(lettersVisible(in: controller))
    }

    func test_emojiKey_inSearch_returnsToThePanel() {
        let controller = makeController()
        controller.emojiTapped()
        visible(EmojiSearchBarView.self, in: controller).first?.onTap?()
        controller.emojiTapped()

        XCTAssertEqual(controller.emojiMode, .panel)
        XCTAssertEqual(visible(EmojiPanelView.self, in: controller).count, 1)
    }

    func test_abc_closesThePanel() {
        let controller = makeController()
        controller.emojiTapped()
        visible(EmojiPanelView.self, in: controller).first?.abcKey.sendActions(for: .touchUpInside)

        XCTAssertEqual(controller.emojiMode, .closed)
        XCTAssertTrue(lettersVisible(in: controller))
        XCTAssertTrue(visible(EmojiPanelView.self, in: controller).isEmpty)
        XCTAssertTrue(visible(EmojiSearchBarView.self, in: controller).isEmpty)
    }

    // The same field changing (an emoji went in) keeps the panel open.
    func test_textDidChange_inTheSameField_keepsThePanel() {
        let controller = makeController()
        controller.emojiTapped()
        controller.textDidChange(nil)
        XCTAssertEqual(controller.emojiMode, .panel)
    }

    func test_hidingTheKeyboard_closesThePanel() {
        let controller = makeController()
        controller.emojiTapped()
        controller.viewWillDisappear(false)
        XCTAssertEqual(controller.emojiMode, .closed)

        controller.viewDidDisappear(false)
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        XCTAssertEqual(controller.emojiMode, .closed)
        XCTAssertTrue(lettersVisible(in: controller))
        XCTAssertTrue(controller.view.allDescendants(ofType: EmojiPanelView.self).isEmpty,
                      "teardown drops the panel; the next ☺ builds it again")
    }

    // Row 2 while searching: the emoji for every spelling of the word being typed, never the
    // phrase wheel. "srolanh" is spelled ស្រលាញ់ first, which the emoji data lacks; ❤️ 🥰 😍 come
    // from its other spelling before the word is committed.
    func test_typingInSearch_showsResultsForTheComposingWordInRowTwo() {
        let controller = makeController()
        controller.emojiTapped()
        visible(EmojiSearchBarView.self, in: controller).first?.onTap?()
        for letter in "srolanh" {
            let key = UIButton()
            key.setTitle(String(letter), for: .normal)
            controller.letterTapped(key)
        }

        var row: [String] = []
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            row = visible(CandidateRowView.self, in: controller)
                .flatMap { self.visible(UILabel.self, in: $0) }
                .compactMap(\.text).filter { !$0.isEmpty }
            if row.count >= 3 { break }
        }

        XCTAssertEqual(Array(row.prefix(3)), ["❤️", "🥰", "😍"])
        // Row 1: the word in Khmer (its first spelling), then the roman.
        let shown = visible(EmojiSearchFieldView.self, in: controller).first?.text ?? ""
        XCTAssertTrue(shown.hasSuffix(" srolanh"), shown)
        let khmer = shown.dropLast(" srolanh".count)
        XCTAssertFalse(khmer.isEmpty)
        XCTAssertTrue(khmer.unicodeScalars.allSatisfy { (0x1780...0x17FF).contains($0.value) }, shown)
        XCTAssertTrue(visible(PhraseWheelView.self, in: controller).isEmpty)
    }

    private func visible<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.allDescendants(ofType: type).filter { view in
            var current: UIView? = view
            while let v = current, v !== root.superview {
                if v.isHidden || v.alpha < 0.01 { return false }
                current = v.superview
            }
            return true
        }
    }

    // The panel's ⌫ is built after the key layers, so it is wired on its own.
    func test_panelBackspaceIsWired() {
        let controller = makeController()
        controller.emojiTapped()
        let backspace = visible(EmojiPanelView.self, in: controller).first?.backspaceKey
        XCTAssertNotNil(backspace?.onTap)
        XCTAssertNotNil(backspace?.onHoldFire)
        XCTAssertNotNil(backspace?.onHoldEnd)
    }

    // Both chrome rows show while the panel is open: the tool pill and the search bar.
    func test_panelKeepsBothChromeRows() {
        let controller = makeController()
        controller.emojiTapped()
        let metrics = KeyboardLayoutMetrics(device: .phone)
        XCTAssertEqual(
            controller.keyboardHeightConstant ?? 0,
            metrics.baseKeyboardHeight + controller.view.safeAreaInsets.bottom,
            accuracy: 0.5
        )
    }
}
