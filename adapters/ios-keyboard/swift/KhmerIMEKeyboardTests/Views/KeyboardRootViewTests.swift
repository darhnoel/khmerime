import XCTest
@testable import KhmerIMEKeyboard

final class KeyboardRootViewTests: XCTestCase {

    func test_initialStateShowsQwertyLayerOnly() {
        let fixture = makeRootView()

        XCTAssertFalse(fixture.qwertyView.isHidden)
        XCTAssertTrue(fixture.numericView.isHidden)
        XCTAssertTrue(fixture.symbolsView.isHidden)
        XCTAssertFalse(fixture.candidateRowView.isHidden)
    }

    func test_applyCharPickStateKeepsQwertyVisible() {
        let fixture = makeRootView()

        fixture.rootView.apply(.charPick)

        XCTAssertFalse(fixture.qwertyView.isHidden)
        XCTAssertTrue(fixture.numericView.isHidden)
        XCTAssertTrue(fixture.symbolsView.isHidden)
    }

    func test_applyNumericStateShowsNumericLayerOnly() {
        let fixture = makeRootView()

        fixture.rootView.apply(.numeric)

        XCTAssertTrue(fixture.qwertyView.isHidden)
        XCTAssertFalse(fixture.numericView.isHidden)
        XCTAssertTrue(fixture.symbolsView.isHidden)
    }

    func test_applyCharPickStateShowsCandidateRow() {
        let fixture = makeRootView()

        fixture.rootView.apply(.charPick)

        XCTAssertFalse(fixture.candidateRowView.isHidden)
    }

    func test_renderUpdatesBothStripAndCandidateRow() {
        let fixture = makeRootView()
        let state = makeRenderState(candidates: ["ក", "ខ"])

        fixture.rootView.render(state, romanHint: "k", keyboardState: .qwerty)

        XCTAssertEqual(fixture.stripView.renderedRomanHint, "k")
        XCTAssertEqual(fixture.stripView.renderedState, state)
        XCTAssertEqual(fixture.candidateRowView.renderedState, state)
        XCTAssertEqual(fixture.candidateRowView.renderedPresentation, .composition)
    }

    func test_renderInCharPickUsesCharPickCandidatePresentation() {
        let fixture = makeRootView()
        let state = makeRenderState(candidates: ["ក", "ខ"])

        fixture.rootView.render(state, romanHint: "", keyboardState: .charPick)

        XCTAssertEqual(fixture.candidateRowView.renderedState, state)
        XCTAssertEqual(fixture.candidateRowView.renderedPresentation, .charPick)
    }

    func test_renderInCharPickClearsStripInsteadOfRenderingFirstCandidate() {
        let fixture = makeRootView()
        let state = makeRenderState(candidates: ["ង", "្ង", "ញ"])

        fixture.rootView.render(state, romanHint: "", keyboardState: .charPick)

        XCTAssertNil(fixture.stripView.renderedState,
            "CharPick candidates belong only in the Candidate List, never in the collapsed Strip")
        XCTAssertEqual(fixture.stripView.clearCount, 1,
            "CharPick rendering must clear any previously rendered Strip preview")
    }

    // Idle Khmer: row 1 holds the tool pill; row 2 is empty while the row is not loaded or off.
    func test_showIdleChrome_empty_putsThePillInRow1AndLeavesRow2Empty() {
        let fixture = makeRootView()
        var tools: [IdleTool] = []

        fixture.rootView.showIdleChrome(
            content: .empty, appearance: .dark, activeTool: nil, onTool: { tools.append($0) },
            onWordTapped: { _ in }, onWordLongPress: { _, _ in }
        )

        XCTAssertEqual(fixture.stripView.idleToolAppearance, .dark)
        XCTAssertEqual(fixture.stripView.clearCount, 0)
        XCTAssertEqual(fixture.candidateRowView.clearCount, 1, "row 2 is emptied")
        XCTAssertNil(fixture.candidateRowView.idleWords)
        XCTAssertEqual(fixture.candidateRowView.quickAccessItems, [], "the marks row is gone")
        fixture.stripView.idleToolTap?(.settings)
        XCTAssertEqual(tools, [.settings])
    }

    // English between words: the tool pill (globe first) fills the one English row; a typed
    // word's suggestions replace it.
    func test_showEnglishIdle_putsThePillInTheEnglishRow_andSuggestionsReplaceIt() {
        let fixture = makeRootView()
        var tools: [IdleTool] = []

        fixture.rootView.showEnglishIdle(appearance: .light, onTool: { tools.append($0) })

        let pill = fixture.rootView.englishToolPill
        XCTAssertFalse(pill.isHidden)
        XCTAssertEqual(pill.buttons.first?.tag, globeKeyViewTag, "the globe leads the pill")
        XCTAssertEqual(fixture.candidateRowView.clearCount, 1, "the row's words make way for the pill")
        pill.buttons.first { $0.tool == .settings }?.sendActions(for: .touchUpInside)
        XCTAssertEqual(tools, [.settings])

        fixture.rootView.showEnglishSuggestions(["hello"]) { _ in }
        XCTAssertTrue(pill.isHidden)
    }

    // The next words move to row 2; a tap accepts the word.
    func test_showIdleChrome_words_putsTheWordsInRow2() {
        let fixture = makeRootView()
        let items = [IosNextWordItem(text: "ខ្ញុំ", learned: false), IosNextWordItem(text: "ទៅ", learned: true)]
        var accepted: [String] = []

        fixture.rootView.showIdleChrome(
            content: .words(items), appearance: .system, activeTool: .savedWords, onTool: { _ in },
            onWordTapped: { accepted.append($0) }, onWordLongPress: { _, _ in }
        )

        XCTAssertEqual(fixture.candidateRowView.idleWords, items)
        XCTAssertEqual(fixture.stripView.idleToolActive, .savedWords)
        fixture.candidateRowView.idleWordTap?("ទៅ")
        XCTAssertEqual(accepted, ["ទៅ"])
    }

    // Suggest Character with no candidates: row 2 stays empty, with no marks.
    func test_charPickEmpty_showsNoMarks() {
        let fixture = makeRootView()
        fixture.rootView.showIdleChrome(
            content: .words([IosNextWordItem(text: "ខ្ញុំ", learned: false)]), appearance: .system, activeTool: nil, onTool: { _ in },
            onWordTapped: { _ in }, onWordLongPress: { _, _ in }
        )

        fixture.rootView.showCharPickEmpty()

        XCTAssertEqual(fixture.stripView.clearCount, 1)
        XCTAssertEqual(fixture.candidateRowView.clearCount, 1)
        XCTAssertEqual(fixture.candidateRowView.quickAccessItems, [])
        XCTAssertNil(fixture.candidateRowView.idleWords)
    }

    // The idle chrome keeps both rows at their usual heights.
    func test_idleChrome_rowsKeepTheirHeights() {
        let state = makeRenderState(candidates: [])
        let presentation = KeyboardChrome.presentation(
            isEnglish: false, keyboardState: .qwerty, romanHint: "", state: state
        )
        XCTAssertEqual(presentation, .quickAccess)
        XCTAssertEqual(presentation.rows, .stripAndCandidate)

        let fixture = makeRootView()
        let metrics = KeyboardLayoutMetrics(device: .phone)
        fixture.rootView.setChromeRows(presentation.rows)
        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, metrics.stripHeight)
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, metrics.candidateRowHeight)
    }

    // Review Focus 2: a long-press on a learned word in row 2 opens Forget anchored to row 2.
    func test_learnedWordLongPress_inRow2_opensForgetAnchoredToRow2() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        fixture.rootView.setChromeRows(.stripAndCandidate)
        fixture.rootView.layoutIfNeeded()
        let item = IosNextWordItem(text: "ទៅ", learned: true)
        var requests: [(IosNextWordItem, CGRect)] = []
        fixture.rootView.showIdleChrome(
            content: .words([item]), appearance: .system, activeTool: nil, onTool: { _ in },
            onWordTapped: { _ in }, onWordLongPress: { requests.append(($0, $1)) }
        )

        let chipFrame = CGRect(x: 10, y: 5, width: 60, height: 40)
        fixture.candidateRowView.idleWordLongPress?(item, chipFrame)

        XCTAssertEqual(requests.map(\.0), [item])
        let inRoot = fixture.candidateRowView.convert(chipFrame, to: fixture.rootView)
        XCTAssertEqual(requests.first?.1, inRoot)
        XCTAssertGreaterThanOrEqual(inRoot.minY, fixture.candidateRowView.frame.minY,
            "the anchor lies in row 2, below the strip")

        // The card hangs under the chip, and the Undo notice draws over row 2.
        let card = fixture.rootView.forgetCardView
        fixture.rootView.showForget(.card(.learned(word: "ទៅ")), anchor: inRoot)
        XCTAssertEqual(card.cardFrame.minY, inRoot.maxY + ForgetCardView.gap)
        fixture.rootView.showForget(.notice(.learned(word: "ទៅ")), anchor: .zero)
        fixture.rootView.layoutIfNeeded()
        XCTAssertEqual(card.noticeFrame, fixture.candidateRowView.frame)
    }

    // A long-press on a ★ chip reaches onSavedForgetRequest with the chip's frame in root space.
    func test_savedWordLongPress_forwardsSavedForgetRequestInRootSpace() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        fixture.rootView.setChromeRows(.stripAndCandidate)
        fixture.rootView.layoutIfNeeded()
        let word = PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")
        var requests: [(PersonalWord, CGRect)] = []
        fixture.rootView.onSavedForgetRequest = { requests.append(($0, $1)) }

        let chipFrame = CGRect(x: 10, y: 5, width: 60, height: 40)
        fixture.candidateRowView.onSavedWordLongPress?(word, chipFrame)

        XCTAssertEqual(requests.map(\.0), [word])
        XCTAssertEqual(requests.first?.1, fixture.candidateRowView.convert(chipFrame, to: fixture.rootView))
    }

    // The forget card and notice draw on the topmost overlay; the notice covers the candidate row
    // (row 2), where learned words and saved words both sit.
    func test_showForget_drawsTheCardAndTheNoticeOverTheirRow() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        fixture.rootView.setChromeRows(.stripAndCandidate)
        fixture.rootView.layoutIfNeeded()
        let card = fixture.rootView.forgetCardView
        XCTAssertTrue(fixture.rootView.subviews.last === card)
        XCTAssertTrue(card.isHidden)

        fixture.rootView.showForget(.card(.learned(word: "ទៅ")), anchor: CGRect(x: 20, y: 4, width: 60, height: 40))
        XCTAssertFalse(card.isHidden)
        XCTAssertEqual(card.cardFrame.minY, 44 + ForgetCardView.gap)

        fixture.rootView.showForget(.notice(.learned(word: "ទៅ")), anchor: .zero)
        fixture.rootView.layoutIfNeeded()
        XCTAssertEqual(card.noticeFrame, fixture.candidateRowView.frame)

        fixture.rootView.showForget(.notice(.saved(PersonalWord(roman: "meyli", khmer: "ម៉ីលិ"))), anchor: .zero)
        fixture.rootView.layoutIfNeeded()
        XCTAssertEqual(card.noticeFrame, fixture.candidateRowView.frame)

        fixture.rootView.showForget(.hidden, anchor: .zero)
        XCTAssertTrue(card.isHidden)
    }

    func test_clearStrip_alsoClearsCandidateRow() {
        let fixture = makeRootView()
        fixture.rootView.clearStrip()

        XCTAssertEqual(fixture.stripView.clearCount, 1)
        XCTAssertEqual(fixture.candidateRowView.clearCount, 1,
            "candidate row must be cleared whenever the strip is cleared so stale candidates don't linger after a commit")
    }

    // MARK: - chrome collapse / expand

    func test_setChromeRowsNone_collapsesStripAndCandidateRowToZero() {
        let fixture = makeRootView()

        fixture.rootView.setChromeRows(.none)

        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, 0,
            "collapsed chrome must drop the strip height to zero")
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, 0,
            "collapsed chrome must drop the candidate row height to zero")
    }

    func test_setChromeRowsStripOnly_collapsesCandidateRowButKeepsStrip() {
        let fixture = makeRootView()

        fixture.rootView.setChromeRows(.stripOnly)

        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, 56,
            "strip height should remain reserved for the selected phrase preview")
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, 0,
            "candidate row height should collapse when there are no phrase alternatives")
    }

    func test_keyPreviewReanchorsWhenChromeExpansionResizesTheKeyboard() {
        // The first keystroke of a composition expands the chrome: the host grows,
        // the bottom-anchored keys shift down within rootView, and a statically
        // framed popup would ride up over the strip. The popup must re-anchor to
        // its source key on layout.
        let fixture = makeRootView()
        let metrics = KeyboardLayoutMetrics(device: .phone)
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 390, height: metrics.idleKeyboardHeight)
        fixture.rootView.layoutIfNeeded()
        let key = UIView(frame: CGRect(x: 178, y: 60, width: 34, height: 44))
        fixture.qwertyView.addSubview(key)

        fixture.rootView.showKeyPreview(label: "J", from: key)
        let popup = fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }.first
        let frameWhileCollapsed = popup?.frame ?? .zero

        // Composing: host grows by the strip + candidate row.
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 390, height: metrics.baseKeyboardHeight)
        fixture.rootView.layoutIfNeeded()

        let expected = KeyPreviewPopupView.frame(
            sourceFrame: key.convert(key.bounds, to: fixture.rootView),
            in: fixture.rootView.bounds
        )
        guard let popup else { return XCTFail("expected a key preview popup") }
        XCTAssertEqual(popup.frame.minX, expected.minX, accuracy: 0.001)
        XCTAssertEqual(popup.frame.minY, expected.minY, accuracy: 0.001)
        XCTAssertEqual(popup.frame.width, expected.width, accuracy: 0.001)
        XCTAssertEqual(popup.frame.height, expected.height, accuracy: 0.001,
            "popup must re-anchor to its key after the keyboard resizes")
        XCTAssertNotEqual(popup.frame, frameWhileCollapsed,
            "keys moved down with the expanded chrome, so a correctly anchored popup cannot keep its old frame")
    }

    func test_setChromeRowsStripAndCandidate_restoresReservedRowHeights() {
        let fixture = makeRootView()
        fixture.rootView.setChromeRows(.none)

        fixture.rootView.setChromeRows(.stripAndCandidate)

        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, 56,
            "expanded chrome must restore the strip to its reserved height")
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, 44,
            "expanded chrome must restore the candidate row to its reserved height")
    }

    func test_setChromeRowsCandidateOnly_keepsStripCollapsedAndShowsCandidateRow() {
        let fixture = makeRootView()

        fixture.rootView.setChromeRows(.candidateOnly)

        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, 0,
            "CharPick candidates should not reserve the roman strip row")
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, 44,
            "CharPick candidates should reserve only the candidate row")
    }

    func test_keyLayerHeightIsFixedAndUnaffectedByChromeCollapse() {
        let fixture = makeRootView()
        let metrics = KeyboardLayoutMetrics(device: .phone)
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: metrics.baseKeyboardHeight)

        fixture.rootView.setChromeRows(.stripAndCandidate)
        fixture.rootView.layoutIfNeeded()
        XCTAssertEqual(fixture.qwertyView.bounds.height, metrics.idleKeyboardHeight, accuracy: 0.5,
            "key area must equal the fixed idle height while composing")

        fixture.rootView.setChromeRows(.none)
        fixture.rootView.layoutIfNeeded()
        XCTAssertEqual(fixture.qwertyView.bounds.height, metrics.idleKeyboardHeight, accuracy: 0.5,
            "key area height must not change when the chrome collapses — the keys never resize or move")
    }

    // MARK: - key preview popup

    func test_showKeyPreview_addsOneTopmostOverlayAboveTheSourceKey() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: 260)
        let key = UIView(frame: CGRect(x: 100, y: 180, width: 32, height: 44))
        fixture.rootView.addSubview(key)

        fixture.rootView.showKeyPreview(label: "A", from: key)

        let popups = fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }
        XCTAssertEqual(popups.count, 1)
        XCTAssertEqual(popups[0].previewLabel, "A")
        XCTAssertTrue(fixture.rootView.subviews.last === popups[0],
            "key preview popup should render above chrome and key layers")
        XCTAssertLessThan(popups[0].frame.minY, key.frame.minY,
            "key preview popup should sit above the source key")
    }

    func test_showKeyPreview_replacesExistingOverlay() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: 260)
        let firstKey = UIView(frame: CGRect(x: 40, y: 180, width: 32, height: 44))
        let secondKey = UIView(frame: CGRect(x: 180, y: 180, width: 32, height: 44))
        fixture.rootView.addSubview(firstKey)
        fixture.rootView.addSubview(secondKey)

        fixture.rootView.showKeyPreview(label: "A", from: firstKey)
        fixture.rootView.showKeyPreview(label: "B", from: secondKey)

        let popups = fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }
        XCTAssertEqual(popups.count, 1)
        XCTAssertEqual(popups.first?.previewLabel, "B")
    }

    func test_hideKeyPreview_removesOverlay() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: 260)
        let key = UIView(frame: CGRect(x: 100, y: 180, width: 32, height: 44))
        fixture.rootView.addSubview(key)

        fixture.rootView.showKeyPreview(label: "A", from: key)
        fixture.rootView.hideKeyPreview()

        XCTAssertTrue(fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }.isEmpty)
    }

    func test_keyPreviewFrameClampsInsideRootBoundsForEdgeKeys() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: 260)
        let leftKey = UIView(frame: CGRect(x: 0, y: 180, width: 32, height: 44))
        let rightKey = UIView(frame: CGRect(x: 288, y: 180, width: 32, height: 44))
        fixture.rootView.addSubview(leftKey)
        fixture.rootView.addSubview(rightKey)

        fixture.rootView.showKeyPreview(label: "Q", from: leftKey)
        let leftPopup = fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }.first!
        XCTAssertGreaterThanOrEqual(leftPopup.frame.minX, fixture.rootView.bounds.minX + KeyPreviewPopupView.edgeInset)

        fixture.rootView.showKeyPreview(label: "P", from: rightKey)
        let rightPopup = fixture.rootView.subviews.compactMap { $0 as? KeyPreviewPopupView }.first!
        XCTAssertLessThanOrEqual(rightPopup.frame.maxX, fixture.rootView.bounds.maxX - KeyPreviewPopupView.edgeInset)
    }

    func test_keyPreviewDoesNotChangeChromeOrKeyLayerHeights() {
        let fixture = makeRootView()
        fixture.rootView.frame = CGRect(x: 0, y: 0, width: 320, height: KeyboardLayoutMetrics(device: .phone).baseKeyboardHeight)
        fixture.rootView.setChromeRows(.stripAndCandidate)
        fixture.rootView.layoutIfNeeded()
        let stripHeight = fixture.rootView.stripHeightConstraint.constant
        let candidateHeight = fixture.rootView.candidateRowHeightConstraint.constant
        let qwertyHeight = fixture.qwertyView.bounds.height
        let key = UIView(frame: CGRect(x: 100, y: 180, width: 32, height: 44))
        fixture.rootView.addSubview(key)

        fixture.rootView.showKeyPreview(label: "A", from: key)
        fixture.rootView.hideKeyPreview()

        XCTAssertEqual(fixture.rootView.stripHeightConstraint.constant, stripHeight)
        XCTAssertEqual(fixture.rootView.candidateRowHeightConstraint.constant, candidateHeight)
        XCTAssertEqual(fixture.qwertyView.bounds.height, qwertyHeight)
    }

    func test_applySpellShowsTheSpellingViewsInPlaceOfStripCandidatesAndKeys() {
        let fixture = makeRootView()

        fixture.rootView.apply(.spell)

        XCTAssertTrue(fixture.qwertyView.isHidden)
        XCTAssertTrue(fixture.numericView.isHidden)
        XCTAssertTrue(fixture.symbolsView.isHidden)
        XCTAssertTrue(fixture.candidateRowView.isHidden)
        XCTAssertTrue(fixture.stripView.isHidden)
        XCTAssertFalse(fixture.rootView.spellStripView.isHidden)
        XCTAssertFalse(fixture.rootView.spellKeyAreaView.isHidden)

        fixture.rootView.apply(.qwerty)

        XCTAssertFalse(fixture.qwertyView.isHidden)
        XCTAssertFalse(fixture.stripView.isHidden)
        XCTAssertTrue(fixture.rootView.spellStripView.isHidden)
        XCTAssertTrue(fixture.rootView.spellKeyAreaView.isHidden)
    }

    // While the subscript toggle is on, consonants show their subscript and ឡ stays plain.
    func test_spellKeysShowSubscriptsWhileArmed() {
        let fixture = makeRootView()
        let editor = KhmerSpellEditor(initial: "ស")
        let armed = editor.toggleCoeng()

        fixture.rootView.renderSpell(roman: "srey", snapshot: armed, notice: nil)

        let labels = fixture.rootView.spellKeyAreaView.keyLabels
        XCTAssertEqual(labels.first?.first, "◌្ក")
        XCTAssertTrue(labels.last?.contains("ឡ") == true)
    }

    private func makeRootView() -> (
        rootView: KeyboardRootView,
        stripView: SpyStripView,
        qwertyView: UIView,
        numericView: UIView,
        symbolsView: UIView,
        candidateRowView: SpyCandidateRowView
    ) {
        let stripView = SpyStripView()
        let candidateRowView = SpyCandidateRowView()
        let qwertyView = UIView()
        let numericView = UIView()
        let symbolsView = UIView()

        let rootView = KeyboardRootView(
            metrics: KeyboardLayoutMetrics(device: .phone),
            stripView: stripView,
            qwertyView: qwertyView,
            numericView: numericView,
            symbolsView: symbolsView,
            candidateRowView: candidateRowView
        )

        return (rootView, stripView, qwertyView, numericView, symbolsView, candidateRowView)
    }

    private func makeRenderState(candidates: [String]) -> IosRenderState {
        IosRenderState(
            candidates: candidates,
            selectedIndex: nil,
            preedit: "",
            segments: [],
            focusedSegmentIndex: nil,
            commitText: nil,
            segmentEditActive: false,
            segmentEditIndex: nil,
            phraseCandidates: [],
            selectedPhraseIndex: 0
        )
    }
}

private final class SpyStripView: UIView, KeyboardStripDisplaying {
    var renderedState: IosRenderState?
    var renderedRomanHint: String?
    var clearCount = 0
    var idleToolAppearance: KeyboardAppearance?
    var idleToolActive: IdleTool?
    var idleToolTap: ((IdleTool) -> Void)?

    func render(_ state: IosRenderState, romanBuffer: String, cursor: Int?) {
        renderedState = state
        renderedRomanHint = romanBuffer
    }

    func clear() {
        clearCount += 1
    }

    func showIdleTools(appearance: KeyboardAppearance, active: IdleTool?, onTap: @escaping (IdleTool) -> Void) {
        idleToolAppearance = appearance
        idleToolActive = active
        idleToolTap = onTap
    }
}

private final class SpyCandidateRowView: UIView, KeyboardCandidateRowDisplaying {
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)?
    var renderedState: IosRenderState?
    var renderedPresentation: CandidateRowPresentation?
    var clearCount = 0
    var quickAccessItems: [QuickAccessItem] = []
    var idleWords: [IosNextWordItem]?
    var idleWordTap: ((String) -> Void)?
    var idleWordLongPress: ((IosNextWordItem, CGRect) -> Void)?

    func render(_ state: IosRenderState, presentation: CandidateRowPresentation) {
        renderedState = state
        renderedPresentation = presentation
    }

    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void) {
        quickAccessItems = items
    }

    func showIdleWords(
        _ items: [IosNextWordItem],
        onTap: @escaping (String) -> Void,
        onLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    ) {
        idleWords = items
        quickAccessItems = []
        idleWordTap = onTap
        idleWordLongPress = onLongPress
    }

    func clear() {
        clearCount += 1
        idleWords = nil
        quickAccessItems = []
    }
}
