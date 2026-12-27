import XCTest
@testable import KhmerIMEKeyboard

// The lit language key and the letters typed agree: EN and ✦ taps in any order, one field to the
// next, and the keyboard closed and reopened (a new handler and session around one LanguageMode).
final class LanguageModeSyncTests: XCTestCase {

    private let languageMode = LanguageMode()

    private func openKeyboard(
        dispatcher: KeyboardDispatcher = SynchronousDispatcher(), text: String = ""
    ) -> (KeyboardInputHandler, MockTextProxy) {
        let proxy = MockTextProxy()
        proxy.insertText(text)
        let handler = KeyboardInputHandler(
            proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher, languageMode: languageMode)
        handler.focusIn()
        return (handler, proxy)
    }

    private func type(_ word: String, into handler: KeyboardInputHandler) {
        word.forEach { handler.sendChar(String($0)) }
    }

    // Runs the session queue in order, then main in order, until both are empty.
    private func drain(_ dispatcher: QueueingDispatcher) {
        while true {
            if !dispatcher.sessionBlocks.isEmpty {
                dispatcher.sessionBlocks.removeFirst()()
            } else if !dispatcher.mainBlocks.isEmpty {
                dispatcher.mainBlocks.removeFirst()()
            } else {
                return
            }
        }
    }

    // MARK: - EN out of ✦

    func test_englishFromCharPick_typesLatin() {
        let (handler, proxy) = openKeyboard()
        handler.togglePanel()

        handler.toggleEnglish()
        type("ok", into: handler)

        XCTAssertTrue(handler.isEnglishMode)
        XCTAssertEqual(handler.keyboardState, .qwerty, "✦ is off while EN is on")
        XCTAssertEqual(proxy.text, "ok")
    }

    func test_englishFromCharPick_thenKhmer_commitsTheWord() {
        let (handler, proxy) = openKeyboard()
        handler.togglePanel()
        handler.toggleEnglish()
        handler.toggleEnglish()

        type("khnhom", into: handler)
        handler.returnTapped()

        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_charPickTapFinishingAfterEnglish_isIgnored() {
        let dispatcher = QueueingDispatcher()
        let (handler, proxy) = openKeyboard(dispatcher: dispatcher)

        handler.togglePanel()
        handler.toggleEnglish()
        drain(dispatcher)

        XCTAssertEqual(handler.keyboardState, .qwerty)
        XCTAssertTrue(handler.isEnglishMode)
        type("ok", into: handler)
        XCTAssertEqual(proxy.text, "ok")

        handler.toggleEnglish()
        type("khnhom", into: handler)
        handler.returnTapped()
        drain(dispatcher)
        XCTAssertEqual(proxy.text, "okខ្ញុំ", "the session left ✦ too")
    }

    func test_charPickLookupFinishingAfterEnglish_isNotDrawn() {
        let dispatcher = QueueingDispatcher()
        let (handler, _) = openKeyboard(dispatcher: dispatcher)
        handler.togglePanel()
        drain(dispatcher)
        var drawn: [String] = []
        handler.onRender = { state, _ in drawn += state.candidates }

        handler.sendChar("k")
        handler.toggleEnglish()
        drain(dispatcher)

        XCTAssertEqual(drawn, [])
    }

    // MARK: - ✦ out through another layer

    func test_charPickThen123ThenABC_composesKhmer() {
        let (handler, proxy) = openKeyboard()
        handler.togglePanel()
        handler.switchLayer(to: .numeric)
        handler.switchLayer(to: .qwerty)

        type("khnhom", into: handler)
        XCTAssertEqual(proxy.text, "khnhom", "the letters compose in the field")
        handler.returnTapped()

        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_charPickThen123_clearsTheCandidates() {
        let (handler, _) = openKeyboard()
        handler.togglePanel()
        handler.sendChar("k")
        var cleared = false
        handler.onStripClear = { cleared = true }

        handler.switchLayer(to: .numeric)

        XCTAssertTrue(cleared)
        XCTAssertNil(handler.lastState)
    }

    // The last tap wins: 123 pressed while ✦ is still on its way stays on 123.
    func test_charPickTapFinishingAfter123_isIgnored() {
        let dispatcher = QueueingDispatcher()
        let (handler, proxy) = openKeyboard(dispatcher: dispatcher)
        handler.togglePanel()
        handler.switchLayer(to: .numeric)
        drain(dispatcher)

        XCTAssertEqual(handler.keyboardState, .numeric)
        handler.switchLayer(to: .qwerty)
        type("khnhom", into: handler)
        handler.returnTapped()
        drain(dispatcher)
        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_charPickTwice_composesKhmer() {
        let dispatcher = QueueingDispatcher()
        let (handler, proxy) = openKeyboard(dispatcher: dispatcher)
        handler.togglePanel()
        drain(dispatcher)
        handler.togglePanel()
        type("khnhom", into: handler)
        handler.returnTapped()
        drain(dispatcher)

        XCTAssertEqual(handler.keyboardState, .qwerty)
        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    // MARK: - Closed and reopened

    func test_englishStaysOnWhenTheKeyboardReopens() {
        let (first, _) = openKeyboard()
        first.toggleEnglish()
        first.focusOut()

        let (next, proxy) = openKeyboard()

        XCTAssertTrue(next.isEnglishMode)
        type("ok", into: next)
        XCTAssertEqual(proxy.text, "ok")
    }

    func test_englishTurnedOff_staysOffWhenTheKeyboardReopens() {
        let (first, _) = openKeyboard()
        first.toggleEnglish()
        let (second, _) = openKeyboard()
        second.toggleEnglish()

        let (third, _) = openKeyboard()

        XCTAssertFalse(third.isEnglishMode)
    }

    func test_focusIn_reportsEnglish_soTheKeyLights() {
        languageMode.isEnglish = true
        let handler = KeyboardInputHandler(
            proxy: MockTextProxy(), session: KeyboardSession(), dispatcher: SynchronousDispatcher(),
            languageMode: languageMode)
        var reported: [Bool] = []
        handler.onEnglishModeChanged = { reported.append($0) }

        handler.focusIn()

        XCTAssertEqual(reported, [true])
    }

    // iOS can keep two keyboards alive: EN pressed on one shows on the other when it comes back.
    func test_focusIn_followsEnglishTurnedOffOnAnotherKeyboard() {
        languageMode.isEnglish = true
        let (first, proxy) = openKeyboard()
        let (second, _) = openKeyboard()
        second.toggleEnglish()
        var reported: [Bool] = []
        first.onEnglishModeChanged = { reported.append($0) }

        first.focusIn()

        XCTAssertEqual(reported, [false])
        type("khnhom", into: first)
        first.returnTapped()
        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_reopenedInEnglish_suggestsForTheWordAtTheCaret() {
        languageMode.isEnglish = true
        let proxy = MockTextProxy()
        proxy.insertText("hel")
        let handler = KeyboardInputHandler(
            proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher(),
            languageMode: languageMode)
        handler.completeEnglish = { [$0 + "!"] }
        var shown: [String] = []
        handler.onEnglishSuggestions = { shown = $0 }

        handler.focusIn()

        XCTAssertEqual(shown, ["hel!"])
        XCTAssertTrue(handler.isTypingEnglishWord)
    }

    // MARK: - ✦ ends with its field

    func test_charPick_isNotCarriedIntoTheNextFocus() {
        let (handler, proxy) = openKeyboard()
        handler.togglePanel()
        handler.focusOut()
        handler.focusIn()

        XCTAssertEqual(handler.keyboardState, .qwerty)
        type("khnhom", into: handler)
        handler.returnTapped()
        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    // Focus can move to another field in the same app with the keyboard still up.
    func test_charPick_endsWhenAnotherFieldTakesTheKeyboard() {
        let (handler, proxy) = openKeyboard()
        var document = "first"
        handler.currentDocument = { document }
        handler.togglePanel()

        document = "second"
        handler.textDidChange()

        XCTAssertEqual(handler.keyboardState, .qwerty)
        type("khnhom", into: handler)
        handler.returnTapped()
        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_charPick_staysOnWhileTheSameFieldChanges() {
        let (handler, _) = openKeyboard()
        handler.currentDocument = { "only" }
        handler.togglePanel()
        handler.sendChar("k")
        handler.selectCandidate(at: 0)

        handler.textDidChange()

        XCTAssertEqual(handler.keyboardState, .charPick)
    }
}
