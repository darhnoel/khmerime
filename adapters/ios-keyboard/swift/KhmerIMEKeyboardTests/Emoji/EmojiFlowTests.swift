import XCTest
@testable import KhmerIMEKeyboard

// The emoji panel's states (closed → panel ⇄ search → closed) and what each step does to the text:
// the query is typed by the real input handler into the search buffer, emoji go to the app.
final class EmojiFlowTests: XCTestCase {

    private static let laugh = "សើច"
    // The engine's first spelling of "srolanh" (data/roman_lookup.csv), missing from the emoji data.
    private static let loveVariant = "ស្រលាញ់"
    private static let love = "ស្រឡាញ់"
    private static let catalog: EmojiCatalog = {
        let url = Bundle(for: EmojiFlowTests.self).url(forResource: "emoji-km", withExtension: "tsv")!
        return EmojiCatalog(tsv: try! String(contentsOf: url, encoding: .utf8))
    }()

    private var suite = ""
    private var defaults: UserDefaults!
    private var app: MockTextProxy!
    private var router: RoutingTextProxy!
    private var handler: KeyboardInputHandler!
    private var flow: EmojiFlow!
    private var changes = 0
    private var loads = 0
    private var document: AnyHashable = "field-1"

    override func setUp() {
        super.setUp()
        suite = "test.emoji-flow.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        app = MockTextProxy()
        router = RoutingTextProxy(app: app)
        handler = KeyboardInputHandler(proxy: router, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        flow = EmojiFlow(
            router: router,
            recentsStore: EmojiRecentsStore(defaults: defaults),
            loader: { [unowned self] done in
                self.loads += 1
                done(Self.catalog)
            },
            schedule: { $0() }
        )
        flow.handler = handler
        flow.currentDocument = { [unowned self] in self.document }
        flow.onChange = { [unowned self] in self.changes += 1 }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    // MARK: - Opening

    func test_startsClosed_andLoadsNothing() {
        XCTAssertEqual(flow.mode, .closed)
        XCTAssertEqual(loads, 0, "the data is read on the first ☺ tap, not before")
        XCTAssertEqual(flow.sections, [])
    }

    func test_emojiKey_opensThePanel_andLoadsTheDataOnce() {
        flow.emojiKeyTapped()
        XCTAssertEqual(flow.mode, .panel)
        XCTAssertGreaterThan(changes, 0)
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(flow.sections.first?.kind, .category(.smileys), "no Recent section while it is empty")

        flow.abcTapped()
        flow.emojiKeyTapped()
        XCTAssertEqual(loads, 1)
    }

    func test_emojiKey_fromAnotherLayer_bringsTheLetterKeysBack() {
        handler.switchLayer(to: .numeric)
        flow.emojiKeyTapped()
        XCTAssertEqual(handler.keyboardState, .qwerty)
    }

    // MARK: - Search

    func test_searchBar_opensSearch_andTheHandlerTypesIntoTheQuery() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        XCTAssertEqual(flow.mode, .search)
        XCTAssertEqual(router.target, .search)
        XCTAssertFalse(handler.learningAllowed, "nothing typed into the search is learned")

        "srolanh".forEach { handler.sendChar(String($0)) }
        XCTAssertEqual(flow.query, "srolanh")
        XCTAssertEqual(app.text, "")
    }

    func test_results_followTheQuery() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        XCTAssertEqual(flow.results, [])
        router.search.insertText(Self.laugh)
        XCTAssertEqual(flow.results, Self.catalog.search(Self.laugh))
        XCTAssertEqual(flow.results.first, "😂")
    }

    func test_back_returnsToThePanel_committingTheQueryIntoTheBuffer_andClearsIt() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        "srolanh".forEach { handler.sendChar(String($0)) }

        flow.backTapped()

        XCTAssertEqual(flow.mode, .panel)
        XCTAssertEqual(router.target, .app)
        XCTAssertEqual(flow.query, "")
        XCTAssertEqual(app.text, "", "the word being typed never reaches the app")
        XCTAssertTrue(handler.learningAllowed)
    }

    func test_emojiKey_inSearch_returnsToThePanel() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        router.search.insertText(Self.laugh)
        flow.emojiKeyTapped()
        XCTAssertEqual(flow.mode, .panel)
        XCTAssertEqual(flow.query, "")
        XCTAssertEqual(router.target, .app)
    }

    // MARK: - Queries while a word is typed

    // Composing: every candidate spelling (top 5) after the committed text before the word.
    func test_queries_whileComposing_areEachSpellingAfterTheCommittedText() {
        let spellings = ["a", "b", "c", "d", "e", "f"]
        XCTAssertEqual(
            EmojiFlow.queries(text: Self.laugh + "srolanh", romanHint: "srolanh", spellings: spellings),
            ["a", "b", "c", "d", "e"].map { Self.laugh + $0 }
        )
        XCTAssertEqual(EmojiFlow.queries(text: Self.laugh, romanHint: "", spellings: []), [Self.laugh])
        XCTAssertEqual(EmojiFlow.queries(text: "srolanh", romanHint: "srolanh", spellings: []), ["srolanh"],
                       "no spellings yet: the text as it is")
    }

    func test_results_searchEverySpelling() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        router.search.insertText("srolanh")
        flow.compositionChanged(romanHint: "srolanh", spellings: [Self.loveVariant, Self.love])
        XCTAssertEqual(Array(flow.results.prefix(3)), ["❤️", "🥰", "😍"])
        flow.compositionChanged(romanHint: "srolanh", spellings: [Self.loveVariant])
        XCTAssertEqual(flow.results, [])
    }

    // The real engine spells "srolanh" ស្រលាញ់ first; searching its other spellings finds ❤️ 🥰 😍
    // before the word is committed.
    func test_typingSrolanh_withoutCommitting_findsLove() {
        handler.onRender = { [unowned self] state, romanHint in
            self.flow.compositionChanged(romanHint: romanHint, spellings: EmojiFlow.spellings(of: state))
        }
        flow.emojiKeyTapped()
        flow.searchTapped()
        "srolanh".forEach { handler.sendChar(String($0)) }

        XCTAssertEqual(flow.query, "srolanh")
        XCTAssertEqual(Array(flow.results.prefix(3)), ["❤️", "🥰", "😍"], "spellings: \(flow.spellings)")
    }

    // MARK: - What the search field shows

    // The committed text, then the word being typed in its first Khmer spelling; the roman only
    // while there is no spelling yet.
    // The field: the Khmer (committed text + first spelling), then the roman being typed (drawn
    // small and grey); with nothing composing, the buffer text alone.
    func test_display_isTheKhmerThenTheRoman() {
        XCTAssertEqual(
            EmojiFlow.display(text: Self.laugh + "srolanh", romanHint: "srolanh", spellings: [Self.loveVariant, Self.love]),
            EmojiQueryDisplay(khmer: Self.laugh + Self.loveVariant, roman: "srolanh")
        )
        XCTAssertEqual(EmojiFlow.display(text: "srolanh", romanHint: "srolanh", spellings: []),
                       EmojiQueryDisplay(khmer: "", roman: "srolanh"), "no spelling yet")
        XCTAssertEqual(EmojiFlow.display(text: Self.laugh, romanHint: "", spellings: []),
                       EmojiQueryDisplay(khmer: Self.laugh, roman: ""))
    }

    // The roman is also searched in English: the word being typed, or plain-letter buffer text.
    func test_englishQuery_isTheRomanBeingTyped_orPlainLetters() {
        XCTAssertEqual(EmojiFlow.englishQuery(text: Self.laugh + "srolanh", romanHint: "srolanh"), "srolanh")
        XCTAssertEqual(EmojiFlow.englishQuery(text: "red heart", romanHint: ""), "red heart")
        XCTAssertNil(EmojiFlow.englishQuery(text: Self.laugh, romanHint: ""))
        XCTAssertNil(EmojiFlow.englishQuery(text: "  ", romanHint: ""))
    }

    func test_typingLove_findsTheRedHeartInEnglish() {
        handler.onRender = { [unowned self] state, romanHint in
            self.flow.compositionChanged(romanHint: romanHint, spellings: EmojiFlow.spellings(of: state))
        }
        flow.emojiKeyTapped()
        flow.searchTapped()
        "love".forEach { handler.sendChar(String($0)) }
        XCTAssertTrue(flow.results.contains("❤️"), "\(flow.results)")
    }

    func test_typingSrolanh_theFieldShowsTheEnginesFirstSpelling_notTheRoman() {
        handler.onRender = { [unowned self] state, romanHint in
            self.flow.compositionChanged(romanHint: romanHint, spellings: EmojiFlow.spellings(of: state))
        }
        flow.emojiKeyTapped()
        flow.searchTapped()
        "srolanh".forEach { handler.sendChar(String($0)) }

        let first = EmojiFlow.spellings(of: handler.lastState!).first
        XCTAssertNotNil(first)
        XCTAssertEqual(flow.display, EmojiQueryDisplay(khmer: first!, roman: "srolanh"))
        XCTAssertEqual(flow.query, "srolanh", "the buffer still holds the roman the handler edits")
    }

    // MARK: - Closing

    func test_abc_closesThePanel() {
        flow.emojiKeyTapped()
        flow.abcTapped()
        XCTAssertEqual(flow.mode, .closed)
        XCTAssertEqual(router.target, .app)
    }

    func test_close_fromSearch_givesTheAppBack() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        "srolanh".forEach { handler.sendChar(String($0)) }
        flow.close()
        XCTAssertEqual(flow.mode, .closed)
        XCTAssertEqual(router.target, .app)
        XCTAssertEqual(app.text, "")
        handler.sendChar("a")
        XCTAssertEqual(app.text, "a", "typing reaches the app again")
    }

    func test_textDidChange_inAnotherField_closes() {
        flow.emojiKeyTapped()
        flow.textDidChange()
        XCTAssertEqual(flow.mode, .panel, "the same field changing (an emoji went in) keeps the panel")
        document = "field-2"
        flow.textDidChange()
        XCTAssertEqual(flow.mode, .closed)
    }

    // MARK: - Choosing an emoji

    func test_select_inThePanel_typesIntoTheApp_andGoesFirstInRecent() {
        flow.emojiKeyTapped()
        flow.select("🔥")
        flow.select("😀")
        XCTAssertEqual(app.text, "🔥😀")
        XCTAssertEqual(flow.recents, ["😀", "🔥"])
        XCTAssertEqual(EmojiRecentsStore(defaults: defaults).load(), ["😀", "🔥"])
    }

    func test_select_inSearch_typesIntoTheApp_andKeepsTheQuery() {
        flow.emojiKeyTapped()
        flow.searchTapped()
        router.search.insertText(Self.laugh)
        flow.select("😂")
        XCTAssertEqual(app.text, "😂")
        XCTAssertEqual(flow.query, Self.laugh)
        XCTAssertEqual(flow.mode, .search)
    }

    func test_recent_isTheFirstSectionOnTheNextOpen() {
        flow.emojiKeyTapped()
        flow.select("🔥")
        flow.abcTapped()
        flow.emojiKeyTapped()
        XCTAssertEqual(flow.sections.first, EmojiSection(kind: .recent, emoji: ["🔥"]))
    }
}
