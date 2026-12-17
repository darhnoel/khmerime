import XCTest
@testable import KhmerIMEKeyboard

// The emoji search field's text (a TextProxy the input handler can type into) and the proxy that
// routes the handler's edits to it or to the app.
final class EmojiSearchBufferTests: XCTestCase {

    // MARK: - Buffer

    func test_buffer_insertsAndDeletesAtTheCaret() {
        let buffer = EmojiSearchBuffer()
        buffer.insertText("ab")
        buffer.insertText("c")
        XCTAssertEqual(buffer.text, "abc")
        buffer.deleteBackward()
        XCTAssertEqual(buffer.text, "ab")
        XCTAssertEqual(buffer.documentContextBeforeInput, "ab")
        XCTAssertEqual(buffer.documentContextAfterInput, "")
    }

    func test_buffer_caretMovesAndEditsInTheMiddle() {
        let buffer = EmojiSearchBuffer()
        buffer.insertText("ac")
        buffer.adjustTextPosition(byCharacterOffset: -1)
        XCTAssertEqual(buffer.caret, 1)
        buffer.insertText("b")
        XCTAssertEqual(buffer.text, "abc")
        XCTAssertEqual(buffer.documentContextBeforeInput, "ab")
        XCTAssertEqual(buffer.documentContextAfterInput, "c")
        buffer.adjustTextPosition(byCharacterOffset: -10)
        XCTAssertEqual(buffer.caret, 0)
        buffer.deleteBackward()
        XCTAssertEqual(buffer.text, "abc", "nothing before the caret to delete")
        buffer.adjustTextPosition(byCharacterOffset: 10)
        XCTAssertEqual(buffer.caret, 3)
    }

    // A one-line field: Return types nothing into it.
    func test_buffer_dropsNewlines() {
        let buffer = EmojiSearchBuffer()
        buffer.insertText("a\n")
        buffer.insertText("\n")
        XCTAssertEqual(buffer.text, "a")
    }

    func test_buffer_neverLearnsAndClears() {
        let buffer = EmojiSearchBuffer()
        buffer.insertText("abc")
        XCTAssertFalse(buffer.allowsLearning)
        buffer.clear()
        XCTAssertEqual(buffer.text, "")
        XCTAssertEqual(buffer.caret, 0)
    }

    func test_buffer_reportsEachChange() {
        let buffer = EmojiSearchBuffer()
        var changes = 0
        buffer.onChange = { changes += 1 }
        buffer.insertText("a")
        buffer.deleteBackward()
        buffer.deleteBackward()     // nothing left: no change
        XCTAssertEqual(changes, 2)
    }

    // MARK: - Routing proxy

    func test_router_sendsEditsToTheApp_byDefault() {
        let app = MockTextProxy()
        let router = RoutingTextProxy(app: app)
        router.insertText("x")
        XCTAssertEqual(app.text, "x")
        XCTAssertEqual(router.search.text, "")
        XCTAssertEqual(router.documentContextBeforeInput, "x")
    }

    func test_router_sendsEditsToTheSearchBuffer_whileSearching() {
        let app = MockTextProxy()
        app.text = "hello"
        let router = RoutingTextProxy(app: app)
        router.target = .search
        router.insertText("ab")
        router.deleteBackward()
        XCTAssertEqual(app.text, "hello")
        XCTAssertEqual(router.search.text, "a")
        XCTAssertEqual(router.documentContextBeforeInput, "a")
    }

    func test_router_learningIsOffWhileSearching() {
        let app = MockTextProxy()
        let router = RoutingTextProxy(app: app)
        XCTAssertTrue(router.allowsLearning)
        router.target = .search
        XCTAssertFalse(router.allowsLearning)
        router.target = .app
        app.allowsLearning = false
        XCTAssertFalse(router.allowsLearning)
    }

    // MARK: - Typing a query with the real input handler

    private func makeHandler() -> (KeyboardInputHandler, RoutingTextProxy, MockTextProxy) {
        let app = MockTextProxy()
        let router = RoutingTextProxy(app: app)
        let handler = KeyboardInputHandler(proxy: router, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        return (handler, router, app)
    }

    func test_typingAQuery_romanThenKhmerLandInTheBuffer_notTheApp() {
        let (handler, router, app) = makeHandler()
        router.target = .search
        handler.textTargetChanged()
        "srolanh".forEach { handler.sendChar(String($0)) }
        XCTAssertEqual(router.search.text, "srolanh", "the field shows the roman while it is typed")

        handler.commitComposition()

        XCTAssertEqual(app.text, "", "nothing reaches the app")
        XCTAssertFalse(router.search.text.isEmpty)
        let nonKhmer = router.search.text.unicodeScalars.filter { !(0x1780...0x17FF).contains($0.value) }
        XCTAssertTrue(nonKhmer.isEmpty, "the committed Khmer replaces the roman: \(router.search.text)")
    }

    func test_commitPendingComposition_landsInTheBufferBeforeTheCallback() {
        let (handler, router, app) = makeHandler()
        router.target = .search
        "srolanh".forEach { handler.sendChar(String($0)) }
        var textAtCallback: String?
        handler.commitPendingComposition {
            textAtCallback = router.search.text
            router.target = .app
        }
        XCTAssertNotNil(textAtCallback)
        XCTAssertNotEqual(textAtCallback, "")
        XCTAssertNotEqual(textAtCallback, "srolanh")
        XCTAssertEqual(app.text, "")
    }

    func test_commitPendingComposition_withNothingComposed_justCallsBack() {
        let (handler, _, app) = makeHandler()
        var called = false
        handler.commitPendingComposition { called = true }
        XCTAssertTrue(called)
        XCTAssertEqual(app.text, "")
    }

    // A space typed into the search does not make a later Return delete the app's last character.
    func test_textTargetChanged_forgetsTheSearchFieldsTrailingSpace() {
        let (handler, router, app) = makeHandler()
        app.text = "ok"
        router.target = .search
        handler.textTargetChanged()
        handler.spaceTapped()
        router.target = .app
        handler.textTargetChanged()
        handler.returnTapped()
        XCTAssertEqual(app.text, "ok\n")
    }
}
