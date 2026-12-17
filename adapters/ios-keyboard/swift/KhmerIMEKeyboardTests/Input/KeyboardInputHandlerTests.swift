import XCTest
@testable import KhmerIMEKeyboard

// KeyboardInputHandlerTests
// =========================
// Integration-style tests: real Rust session, mock text proxy.
// Each test verifies observable behavior through the public interface —
// what ends up in the text field — not internal state.

final class KeyboardInputHandlerTests: XCTestCase {

    // Convenience: create a fresh handler with a clean MockTextProxy.
    // SynchronousDispatcher keeps all session work inline so tests remain
    // deterministic without XCTestExpectation.
    private func makeHandler() -> (KeyboardInputHandler, MockTextProxy) {
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        return (handler, proxy)
    }

    private func type(_ word: String, into handler: KeyboardInputHandler) {
        word.forEach { handler.sendChar(String($0)) }
    }

    // MARK: - Test B: basic commit

    // Standard IME contract (like Japanese/Chinese keyboards): ⏎ with an active
    // preedit COMMITS the composition only — no newline. A second ⏎ (no preedit)
    // inserts the newline.

    func test_returnWithPreedit_commitsWithoutNewline() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)

        handler.returnTapped()
        handler.textDidChange()     // UIKit fires this after the insertion settles

        XCTAssertFalse(proxy.text.contains("nhom"),
            "roman chars must be deleted on commit")
        XCTAssertFalse(proxy.text.isEmpty,
            "committed text must not be empty")
        XCTAssertFalse(proxy.text.contains("\n"),
            "⏎ with active preedit must commit only — no newline; got \(proxy.text.debugDescription)")
        let nonKhmer = proxy.text.unicodeScalars.filter { !(0x1780...0x17FF).contains($0.value) }
        XCTAssertTrue(nonKhmer.isEmpty,
            "committed text must contain only Khmer characters, got: \(proxy.text.debugDescription)")
    }

    func test_literalKeycap_commitsVisibleCompositionThenInsertsItsLabel() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)

        handler.sendLiteralKeycap("!")

        XCTAssertFalse(proxy.text.contains("nhom"), "the Roman composition must be replaced")
        XCTAssertTrue(proxy.text.hasSuffix("!"), "the committed Khmer must be followed by the literal label")
        XCTAssertEqual(proxy.text.filter { $0 == "!" }.count, 1, "only the final character is literal")
    }

    // A digit long-press on Q–P mid-word commits the word, then types the digit.
    func test_hintDigitMidWord_commitsTheWordThenInsertsTheDigit() {
        let (handler, proxy) = makeHandler()
        type("khnhom", into: handler)

        handler.sendLiteralKeycap("១")

        XCTAssertEqual(proxy.text, "ខ្ញុំ១")
    }

    func test_quickAccess_insertsExactUnicodeOnRepeatedTaps() {
        let (handler, proxy) = makeHandler()

        handler.insertQuickAccess("ៈ")
        handler.insertQuickAccess("។")

        XCTAssertEqual(proxy.text, "ៈ។")
    }

    func test_returnTwice_firstCommitsSecondInsertsNewline() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)

        handler.returnTapped()      // commit (preedit active)
        handler.textDidChange()
        handler.returnTapped()      // newline (no preedit)

        XCTAssertTrue(proxy.text.hasSuffix("\n"),
            "second ⏎ with no preedit must insert the newline; got \(proxy.text.debugDescription)")
        XCTAssertFalse(proxy.text.hasSuffix(" \n"),
            "no space before the newline; got \(proxy.text.debugDescription)")
    }

    // MARK: - Test A: no trailing space before newline

    func test_spaceReturn_noTrailingSpaceBeforeNewline() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.spaceTapped()   // commits ខ្ញុំ, inserts " ", sets trailingSpace
        handler.returnTapped()  // must delete " " before inserting "\n"
        handler.textDidChange()

        XCTAssertTrue(proxy.text.hasSuffix("\n"),
            "returnTapped must insert newline")
        let beforeNewline = String(proxy.text.dropLast())
        XCTAssertFalse(beforeNewline.hasSuffix(" "),
            "trailing space must be removed before newline; got \(proxy.text.debugDescription)")
    }

    func test_returnWithNoComposition_insertsNewlineOnly() {
        let (handler, proxy) = makeHandler()

        handler.returnTapped()
        // No prior composition → pendingAutoSpaceCheck is false → "\n" inserted
        // synchronously, no textDidChange() needed.

        XCTAssertEqual(proxy.text, "\n",
            "return with no composition must insert only a newline")
    }

    func test_returnCommit_doesNotIntroduceSpace() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.returnTapped()      // commit only (preedit active)
        handler.textDidChange()

        XCTAssertFalse(proxy.text.contains(" "),
            "⏎ commit must not introduce a space")
    }

    // MARK: - Space behavior

    func test_space_commitsCompositionWithNoSpace() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.spaceTapped()

        XCTAssertFalse(proxy.text.contains("nhom"),
            "roman chars must be deleted after space")
        XCTAssertFalse(proxy.text.hasSuffix(" "),
            "Khmer has no spaces between words; Space only commits")
    }

    // A space the person types between two words stays.
    func test_spaceReturn_multiWord_preservesTheTypedSpaceBetweenWords() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.spaceTapped()
        handler.spaceTapped()
        type("ttov", into: handler)
        handler.returnTapped()      // commits ttov (preedit active)
        handler.textDidChange()
        handler.returnTapped()      // newline (no preedit)

        let text = proxy.text
        let newlineIndex = text.lastIndex(of: "\n")!
        let beforeNewline = String(text[..<newlineIndex])
        XCTAssertTrue(beforeNewline.contains(" "),
            "space between committed words must be preserved; got \(text.debugDescription)")
        XCTAssertFalse(beforeNewline.hasSuffix(" "),
            "must not have trailing space before newline; got \(text.debugDescription)")
    }

    // MARK: - iOS autocorrect auto-space

    func test_commit_removesIOSAutoSpace() {
        // Simulates real device: iOS appends " " after deleteBackward×N + insertText.
        // ⏎ with preedit commits only; textDidChange() removes the auto-space.
        // A second ⏎ then inserts a clean newline.
        let proxy = MockTextProxy()
        proxy.autoSpaceAfterInsert = true
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        type("nhom", into: handler)

        handler.returnTapped()      // commit (auto-space appended by mock)
        handler.textDidChange()     // removes auto-space
        handler.returnTapped()      // newline

        XCTAssertFalse(proxy.text.hasSuffix(" \n"),
            "iOS auto-space must be removed before newline; got \(proxy.text.debugDescription)")
        XCTAssertTrue(proxy.text.hasSuffix("\n"),
            "must still end with newline")
    }

    func test_commit_removesIOSAutoSpace_onStripTap() {
        // Strip-tap calls commitComposition() directly (no returnTapped).
        // textDidChange() still handles the deferred auto-space check.
        let proxy = MockTextProxy()
        proxy.autoSpaceAfterInsert = true
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        type("nhom", into: handler)

        handler.commitComposition()
        handler.textDidChange()

        XCTAssertFalse(proxy.text.hasSuffix(" "),
            "iOS auto-space must be removed after strip-tap commit; got \(proxy.text.debugDescription)")
    }

    // Holding a Phrase Wheel card commits that phrase in one step: no Space/Enter needed.
    func test_commitPhrase_putsThatPhraseInAtOnce() throws {
        let (handler, proxy) = makeHandler()
        type("khnhomtov", into: handler)
        let phrases = try XCTUnwrap(handler.lastState?.phraseCandidates.map(\.text))
        guard phrases.count >= 2 else { return XCTFail("needs an alternative phrase; got \(phrases)") }
        let index = phrases.count - 1

        handler.commitPhrase(at: index)
        handler.textDidChange()

        XCTAssertEqual(proxy.text, phrases[index], "the held phrase, and nothing else, goes in")
    }

    // English shows the tool pill (with the globe) between words and suggestions while a word
    // is typed; the handler says which.
    func test_typingEnglishWord_isTrueOnlyWhileAWordIsTyped() {
        let (handler, _) = makeHandler()
        handler.toggleEnglish()
        XCTAssertFalse(handler.isTypingEnglishWord)

        type("he", into: handler)
        XCTAssertTrue(handler.isTypingEnglishWord)

        handler.spaceTapped()
        XCTAssertFalse(handler.isTypingEnglishWord)
    }

    // MARK: - Panel state machine

    func test_togglePanel_withComposition_entersCharPick() {
        // ✦ always enters CharPick now — the persistent candidate row (not the
        // panel) is the surface for browsing candidates of an active composition.
        let (handler, _) = makeHandler()
        type("nhom", into: handler)

        handler.togglePanel()

        XCTAssertEqual(handler.keyboardState, .charPick,
            "✦ must enter charPick mode regardless of composition state")
    }

    func test_togglePanel_whenInCharPick_transitionsToQwerty() {
        let (handler, _) = makeHandler()
        handler.togglePanel()   // → .charPick

        handler.togglePanel()   // → .qwerty

        XCTAssertEqual(handler.keyboardState, .qwerty,
            "second ✦ tap must dismiss charPick and return to qwerty")
    }

    func test_togglePanel_withoutComposition_transitionsToCharPick() {
        let (handler, _) = makeHandler()
        // No typing — no candidates, no composition.
        handler.togglePanel()

        XCTAssertEqual(handler.keyboardState, .charPick,
            "✦ with no composition must enter charPick mode")
    }

    func test_onTransition_firedForEveryStateChange() {
        let (handler, _) = makeHandler()
        type("nhom", into: handler)

        var transitions: [KeyboardState] = []
        handler.onTransition = { transitions.append($0) }

        handler.togglePanel()   // → .charPick
        handler.togglePanel()   // → .qwerty

        XCTAssertEqual(transitions, [.charPick, .qwerty],
            "onTransition must fire once per state change in order")
    }

    // MARK: - Tap a strip chip to edit it

    func test_chipTapped_whenComposingSingleWord_commitsInsteadOfOpeningPanel() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)   // single word → segments.isEmpty

        handler.chipTapped(at: 0)
        handler.textDidChange()

        XCTAssertEqual(handler.keyboardState, .qwerty,
            "tapping a single-word chip must commit, not open the panel")
        XCTAssertFalse(proxy.text.contains("nhom"),
            "roman chars must be replaced by the committed Khmer text")
    }

    func test_chipTapped_onDifferentSegment_navigatesFocusWithoutChangingState() {
        let (handler, _) = makeHandler()
        type("khnhomtov", into: handler)   // multi-word phrase, focus starts at segment 0

        handler.chipTapped(at: 1)

        XCTAssertEqual(handler.keyboardState, .qwerty,
            "tapping a different segment must navigate focus only — no panel, no state change")
        XCTAssertEqual(handler.lastState?.focusedSegmentIndex.map { Int($0) }, 1,
            "tapping segment 1 must move focus there")
    }

    // Tap word 2, tap it again: edit mode must open on word 2, not on word 1.
    func test_chipTapped_laterSegmentTwice_editsThatSegment() {
        let (handler, _) = makeHandler()
        type("khnhomtov", into: handler)

        handler.chipTapped(at: 1)
        handler.chipTapped(at: 1)

        XCTAssertEqual(handler.lastState?.segmentEditActive, true,
            "the second tap on word 2 must enter Segment Edit Mode")
        XCTAssertEqual(handler.lastState?.segmentEditIndex.map { Int($0) }, 1,
            "edit mode must be on word 2")
    }

    func test_chipTapped_onAlreadyFocusedSegment_entersInlineEditMode() {
        let (handler, _) = makeHandler()
        type("khnhomtov", into: handler)   // multi-word phrase, focus starts at segment 0

        handler.chipTapped(at: 0)   // re-tap the already-focused segment

        XCTAssertEqual(handler.keyboardState, .qwerty,
            "2-tap-to-edit must stay in qwerty — edit mode renders inline, not via a panel")
        XCTAssertEqual(handler.lastState?.segmentEditActive, true,
            "re-tapping the focused segment must enter Segment Edit Mode")
    }

    // MARK: - Roman cursor

    func test_slideLeftThenFixALetter_keepsTheRestOfThePhrase() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)

        for _ in 0..<5 { XCTAssertTrue(handler.moveCursor(-1)) }
        XCTAssertEqual(handler.romanCursor, 8)
        handler.backspaceTapped()
        handler.sendChar("v")

        XCTAssertEqual(proxy.text, "knhomtovphsar")
        XCTAssertEqual(handler.romanCursor, 8)
    }

    func test_spaceRightAfterMidRomanEdit_commitsTheEditedPhrase() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)
        for _ in 0..<5 { _ = handler.moveCursor(-1) }
        handler.backspaceTapped()
        handler.sendChar("v")

        handler.spaceTapped()

        let (reference, referenceProxy) = makeHandler()
        type("knhomtovphsar", into: reference)
        reference.spaceTapped()
        XCTAssertEqual(proxy.text, referenceProxy.text)
        XCTAssertNil(handler.romanCursor)
    }

    func test_holdBackspaceMidRoman_stopsAtTheStart() {
        let (handler, proxy) = makeHandler()
        type("abcd", into: handler)
        for _ in 0..<2 { _ = handler.moveCursor(-1) }

        for _ in 0..<5 { handler.backspaceHoldFired() }
        handler.backspaceHoldEnded()

        XCTAssertEqual(proxy.text, "cd")
        XCTAssertEqual(handler.romanCursor, 0)
        handler.spaceTapped()
        let (reference, referenceProxy) = makeHandler()
        type("cd", into: reference)
        reference.spaceTapped()
        XCTAssertEqual(proxy.text, referenceProxy.text)
    }

    func test_externalFieldChange_clearsTheCursor() {
        let (handler, proxy) = makeHandler()
        type("abc", into: handler)
        _ = handler.moveCursor(-1)

        proxy.text = ""
        handler.textDidChange()

        XCTAssertNil(handler.romanCursor)
        type("ka", into: handler)
        XCTAssertEqual(proxy.text, "ka")
    }

    func test_slideInPhraseEdit_changesNothing() {
        let (handler, proxy) = makeHandler()
        type("khnhomtov", into: handler)   // multi-word → segments populated
        let focused = handler.lastState?.focusedSegmentIndex.map { Int($0) } ?? 0
        handler.chipTapped(at: focused)    // re-tap the focused segment → Segment Edit Mode
        XCTAssertTrue(handler.lastState?.segmentEditActive == true, "phrase edit is active")
        let before = proxy.text

        XCTAssertFalse(handler.moveCursor(-1))

        XCTAssertEqual(proxy.text, before)
        XCTAssertNil(handler.romanCursor)
    }

    func test_moveAtTheEnd_returnsFalse() {
        let (handler, _) = makeHandler()
        type("ab", into: handler)

        XCTAssertFalse(handler.moveCursor(1))
    }

    // MARK: - The app's caret follows the roman cursor

    // The field's text with `|` at the app's caret.
    private func fieldWithCaret(_ proxy: MockTextProxy) -> String {
        proxy.textBeforeCaret + "|" + proxy.textAfterCaret
    }

    func test_slideWhileComposing_movesTheAppCaret() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)

        for _ in 0..<5 { XCTAssertTrue(handler.moveCursor(-1)) }

        XCTAssertEqual(fieldWithCaret(proxy), "knhomtou|phsar")
    }

    func test_fixALetterAtTheCaret() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)
        for _ in 0..<5 { _ = handler.moveCursor(-1) }

        handler.backspaceTapped()
        handler.sendChar("v")

        XCTAssertEqual(fieldWithCaret(proxy), "knhomtov|phsar")
        XCTAssertEqual(handler.romanCursor, 8)
    }

    func test_spaceMidRoman_commitsTheWholePhrase() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)
        for _ in 0..<5 { _ = handler.moveCursor(-1) }
        handler.backspaceTapped()
        handler.sendChar("v")

        handler.spaceTapped()

        let (reference, referenceProxy) = makeHandler()
        type("knhomtovphsar", into: reference)
        reference.spaceTapped()
        XCTAssertEqual(fieldWithCaret(proxy), fieldWithCaret(referenceProxy))
        XCTAssertEqual(fieldWithCaret(proxy), referenceProxy.text + "|")
    }

    func test_returnAndLiteralKeycapMidRoman_removeTheWholeRoman() {
        let (handler, proxy) = makeHandler()
        type("abcd", into: handler)
        for _ in 0..<2 { _ = handler.moveCursor(-1) }
        handler.returnTapped()
        XCTAssertFalse(proxy.text.contains { "abcd".contains($0) }, "Return left roman in \(proxy.text)")

        let (keycap, keycapProxy) = makeHandler()
        type("abcd", into: keycap)
        for _ in 0..<2 { _ = keycap.moveCursor(-1) }
        keycap.sendLiteralKeycap("។")
        XCTAssertFalse(keycapProxy.text.contains { "abcd".contains($0) },
            "the keycap left roman in \(keycapProxy.text)")
        XCTAssertTrue(fieldWithCaret(keycapProxy).hasSuffix("។|"))
    }

    func test_slideRightBackToTheEnd_putsTheCaretAtTheEnd() {
        let (handler, proxy) = makeHandler()
        type("abcd", into: handler)

        for _ in 0..<2 { _ = handler.moveCursor(-1) }
        for _ in 0..<2 { XCTAssertTrue(handler.moveCursor(1)) }

        XCTAssertEqual(fieldWithCaret(proxy), "abcd|")
        XCTAssertNil(handler.romanCursor)
        XCTAssertFalse(handler.moveCursor(1))
        XCTAssertEqual(fieldWithCaret(proxy), "abcd|")
    }

    func test_ownCaretMove_isNotAnExternalChange() {
        let (handler, proxy) = makeHandler()
        type("abc", into: handler)
        _ = handler.moveCursor(-1)

        handler.textDidChange()

        XCTAssertEqual(handler.romanCursor, 2)
        handler.spaceTapped()
        let (reference, referenceProxy) = makeHandler()
        type("abc", into: reference)
        reference.spaceTapped()
        XCTAssertEqual(proxy.text, referenceProxy.text, "the composition is still there to commit")
    }

    func test_externalChangeMidRoman_stillResets() {
        let (handler, proxy) = makeHandler()
        type("abc", into: handler)
        _ = handler.moveCursor(-1)
        var cleared = false
        handler.onStripClear = { cleared = true }

        proxy.text = ""
        handler.textDidChange()

        XCTAssertNil(handler.romanCursor)
        XCTAssertTrue(cleared, "the composition is reset")
    }

    func test_enMidRoman_leavesTheRomanWithTheCaretAtItsEnd() {
        let (handler, proxy) = makeHandler()
        type("abc", into: handler)
        _ = handler.moveCursor(-1)

        handler.toggleEnglish()

        XCTAssertEqual(fieldWithCaret(proxy), "abc|")
    }

    func test_phraseEditFromAMidRomanCaret_putsTheCaretAtTheEnd() {
        let (handler, proxy) = makeHandler()
        type("khnhomtovkhnhom", into: handler)
        for _ in 0..<3 { _ = handler.moveCursor(-1) }
        let focused = handler.lastState?.focusedSegmentIndex.map { Int($0) } ?? 0

        handler.chipTapped(at: focused)   // re-tap the focused segment → Segment Edit Mode

        XCTAssertTrue(handler.lastState?.segmentEditActive == true, "phrase edit is active")
        XCTAssertEqual(proxy.textAfterCaret, "")
        XCTAssertNil(handler.romanCursor)
    }

    // The next word is typed before the previous commit lands; the slide waits for it.
    func test_slideBeforeTheCommitLands_doesNothing() {
        let dispatcher = QueueingDispatcher()
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        func drain() {
            while !dispatcher.sessionBlocks.isEmpty || !dispatcher.mainBlocks.isEmpty {
                if !dispatcher.sessionBlocks.isEmpty { dispatcher.sessionBlocks.removeFirst()() }
                else { dispatcher.mainBlocks.removeFirst()() }
            }
        }
        handler.focusIn()
        type("khnhom", into: handler)
        handler.spaceTapped()
        type("tov", into: handler)

        XCTAssertFalse(handler.moveCursor(-1))
        XCTAssertNil(handler.romanCursor)
        XCTAssertEqual(proxy.textAfterCaret, "")

        drain()
        XCTAssertTrue(handler.moveCursor(-1), "the slide works again once the Khmer is in")
    }

    // On a device the context lags the caret moves the keyboard sends; the app applies them, and
    // the edits after them, in order.
    func test_fixALetterWhileTheContextLags() {
        let (handler, proxy) = makeHandler()
        type("knhomtouphsar", into: handler)
        proxy.appliesCaretMovesOneAtATime = true

        var cleared = false
        handler.onStripClear = { cleared = true }

        for _ in 0..<5 { XCTAssertTrue(handler.moveCursor(-1)) }
        handler.textDidChange()            // the context still shows the caret at the end
        proxy.applyNextCaretMove()
        handler.textDidChange()            // … then one move in
        handler.backspaceTapped()
        handler.textDidChange()            // the ⌫ waits behind the moves still landing
        proxy.applyNextCaretMove()
        handler.sendChar("v")
        handler.textDidChange()            // so does the `v`
        XCTAssertFalse(cleared, "the keyboard's own edits keep the composition")
        XCTAssertEqual(handler.romanCursor, 8)
        handler.spaceTapped()
        proxy.applyPendingEdits()

        let (reference, referenceProxy) = makeHandler()
        type("knhomtovphsar", into: reference)
        reference.spaceTapped()
        XCTAssertEqual(fieldWithCaret(proxy), fieldWithCaret(referenceProxy))
    }

    func test_phraseEditFromAMidRomanCaretWhileTheContextLags_keepsTheComposition() {
        let (handler, proxy) = makeHandler()
        type("khnhomtovkhnhom", into: handler)
        proxy.appliesCaretMovesOneAtATime = true
        var cleared = false
        handler.onStripClear = { cleared = true }
        for _ in 0..<3 { _ = handler.moveCursor(-1) }
        let focused = handler.lastState?.focusedSegmentIndex.map { Int($0) } ?? 0

        handler.chipTapped(at: focused)    // Segment Edit Mode rewrites the roman
        handler.textDidChange()            // the context still shows the whole roman, caret at the end
        proxy.applyNextCaretMove()
        handler.textDidChange()            // … then the first slide step

        XCTAssertFalse(cleared, "the keyboard's own edits keep the composition")
        XCTAssertTrue(handler.lastState?.segmentEditActive == true)
        guard let editRoman = handler.lastState?.segments[focused].input else { return XCTFail("no segment") }
        proxy.applyPendingEdits()
        XCTAssertEqual(fieldWithCaret(proxy), editRoman + "|")
    }

    // MARK: - Slide moves the app's text caret (nothing composed)

    func test_slideWithNothingComposed_movesTheCaretOneCluster() {
        let (handler, proxy) = makeHandler()
        proxy.insertText("ខ្ញុំទៅ")

        XCTAssertTrue(handler.moveCursor(-1))
        XCTAssertEqual(proxy.textBeforeCaret, "ខ្ញុំ")
        XCTAssertTrue(handler.moveCursor(-1))
        XCTAssertEqual(proxy.textBeforeCaret, "")
        XCTAssertFalse(handler.moveCursor(-1))

        XCTAssertTrue(handler.moveCursor(1))
        XCTAssertEqual(proxy.textBeforeCaret, "ខ្ញុំ")
        XCTAssertEqual(proxy.text, "ខ្ញុំទៅ", "moving the caret never edits the text")
    }

    func test_twoQuickSteps_withLaggingContext_moveTwoClusters() {
        let (handler, proxy) = makeHandler()
        proxy.insertText("ខ្ញុំទៅ")
        proxy.contextLags = true
        proxy.settleContext()

        XCTAssertTrue(handler.moveCursor(-1))
        XCTAssertTrue(handler.moveCursor(-1))   // the context has not caught up yet

        XCTAssertEqual(proxy.textBeforeCaret, "")
        XCTAssertEqual(proxy.textAfterCaret, "ខ្ញុំទៅ")
    }

    func test_threeQuickSteps_contextCaughtUpToStepOneOnly_landOnClusterBoundaries() {
        let (handler, proxy) = makeHandler()
        proxy.insertText("ខ្ញុំទៅផ្សា")
        proxy.appliesCaretMovesOneAtATime = true
        let boundaries: Set<String> = ["ខ្ញុំទៅផ្សា", "ខ្ញុំទៅ", "ខ្ញុំ", ""]

        XCTAssertTrue(handler.moveCursor(-1))   // context still shows the original caret
        XCTAssertTrue(handler.moveCursor(-1))
        proxy.applyNextCaretMove()              // the context now shows step 1 only
        XCTAssertEqual(proxy.textBeforeCaret, "ខ្ញុំទៅ")
        XCTAssertTrue(handler.moveCursor(-1))

        for _ in 0..<3 {
            proxy.applyNextCaretMove()
            XCTAssertTrue(boundaries.contains(proxy.textBeforeCaret),
                "the caret never lands inside a cluster: \(proxy.textBeforeCaret)")
        }
        XCTAssertEqual(proxy.textBeforeCaret, "")
    }

    func test_slideAfterSpace_keepsTheUsersSpace() {
        let (handler, proxy) = makeHandler()
        type("knhom", into: handler)
        handler.spaceTapped()
        handler.spaceTapped()

        XCTAssertTrue(handler.moveCursor(-1))
        XCTAssertTrue(handler.moveCursor(1))
        handler.returnTapped()

        let beforeNewline = proxy.text.components(separatedBy: "\n").first ?? ""
        XCTAssertTrue(proxy.text.contains("\n"), "Return inserts the newline")
        XCTAssertTrue(beforeNewline.hasSuffix(" "), "the user's space survives the slide")
    }

    func test_slideInEnglishMode_movesTheCaret() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()
        type("ab", into: handler)

        XCTAssertTrue(handler.moveCursor(-1))

        XCTAssertEqual(proxy.textBeforeCaret, "a")
        XCTAssertEqual(proxy.textAfterCaret, "b")
    }

    // MARK: - Segment Edit Mode

    func test_enterSegmentEditMode_syncsProxyToEditSegment() {
        let (handler, proxy) = makeHandler()
        type("khnhomtov", into: handler)   // multi-word → segments populated

        guard let state = handler.lastState, !state.segments.isEmpty else {
            XCTFail("khnhomtov must produce segments; got state: \(String(describing: handler.lastState))")
            return
        }
        let focused = state.focusedSegmentIndex.map { Int($0) } ?? 0
        let editRoman = state.segments[focused].input

        handler.chipTapped(at: focused)   // re-tap focused segment → enters Segment Edit Mode

        XCTAssertTrue(handler.lastState?.segmentEditActive == true,
            "chipTapped on focused segment must enter Segment Edit Mode")
        XCTAssertEqual(proxy.text, editRoman,
            "entering Segment Edit Mode must replace the proxy with the edit segment's roman input")
    }

    // The first key in Segment Edit Mode replaces the segment's roman, so the field must
    // show the new roman ("sok"), not the old one with the keys appended ("khnhomsok").
    func test_typingInSegmentEditMode_showsTheRewrittenSegmentInTheField() {
        let (handler, proxy) = makeHandler()
        type("khnhomtov", into: handler)
        guard let state = handler.lastState, !state.segments.isEmpty else {
            XCTFail("khnhomtov must produce segments"); return
        }
        let focused = state.focusedSegmentIndex.map { Int($0) } ?? 0
        handler.chipTapped(at: focused)   // enters Segment Edit Mode

        type("sok", into: handler)

        XCTAssertTrue(handler.lastState?.segmentEditActive == true)
        XCTAssertEqual(handler.lastState?.segments[focused].input, "sok")
        XCTAssertEqual(proxy.text, "sok")
    }

    func test_segmentEditMode_selectCandidate_exitEditModeAndPinsSegment() {
        let (handler, _) = makeHandler()
        type("khnhomtov", into: handler)
        guard let state = handler.lastState, !state.segments.isEmpty else {
            XCTFail("khnhomtov must produce segments"); return
        }
        let focused = state.focusedSegmentIndex.map { Int($0) } ?? 0
        handler.chipTapped(at: focused)   // enters Segment Edit Mode
        XCTAssertTrue(handler.lastState?.segmentEditActive == true)

        handler.selectCandidate(at: 0)   // user taps first candidate to pin the segment

        XCTAssertFalse(handler.lastState?.segmentEditActive == true,
            "selecting a candidate in Segment Edit Mode must exit edit mode and pin the segment")
        XCTAssertFalse(handler.lastState?.segments.isEmpty ?? true,
            "segments must be preserved after pinning")
    }

    func test_segmentEditMode_backspace_removesFromEditSegmentNotFullBuffer() {
        let (handler, proxy) = makeHandler()
        type("khnhomtov", into: handler)

        guard let state = handler.lastState, !state.segments.isEmpty else {
            XCTFail("khnhomtov must produce segments")
            return
        }
        let focused = state.focusedSegmentIndex.map { Int($0) } ?? 0
        let editRoman = state.segments[focused].input

        handler.chipTapped(at: focused)   // enters Segment Edit Mode; proxy = editRoman
        handler.backspaceTapped()         // should remove last char of editRoman only

        XCTAssertEqual(proxy.text, String(editRoman.dropLast()),
            "backspace in Segment Edit Mode must remove the last char of the edit segment, not the full roman buffer")
    }

    // MARK: - Layer switching

    func test_switchLayer_toNumeric() {
        let (handler, _) = makeHandler()
        handler.switchLayer(to: .numeric)
        XCTAssertEqual(handler.keyboardState, .numeric)
    }

    func test_switchLayer_toSymbols() {
        let (handler, _) = makeHandler()
        handler.switchLayer(to: .symbols)
        XCTAssertEqual(handler.keyboardState, .symbols)
    }

    func test_switchLayer_backToQwerty() {
        let (handler, _) = makeHandler()
        handler.switchLayer(to: .numeric)
        handler.switchLayer(to: .qwerty)
        XCTAssertEqual(handler.keyboardState, .qwerty)
    }

    // MARK: - CharPick mode

    // MARK: - CharPick letter tapping

    func test_charPickSelect_insertsKhmerToProxy() {
        let (handler, proxy) = makeHandler()
        handler.togglePanel()
        handler.sendChar("k")   // loads candidates incl. ក

        handler.selectCandidate(at: 0)

        XCTAssertFalse(proxy.text.isEmpty,
            "selecting a charPick candidate must insert text into the proxy")
        let isKhmer = proxy.text.unicodeScalars.allSatisfy { (0x1780...0x17FF).contains($0.value) }
        XCTAssertTrue(isKhmer,
            "inserted text must be Khmer Unicode; got \(proxy.text.debugDescription)")
    }

    func test_charPickSelect_clearsCandidateRowAndStaysInCharPick() {
        let (handler, _) = makeHandler()
        handler.togglePanel()
        handler.sendChar("k")   // loads candidates

        var stripCleared = false
        handler.onStripClear = { stripCleared = true }
        handler.selectCandidate(at: 0)

        XCTAssertTrue(stripCleared,
            "selecting a charPick candidate must clear the candidate row for the next pick")
        XCTAssertEqual(handler.keyboardState, .charPick,
            "charPick mode must persist after candidate selection")
    }

    func test_sendChar_inCharPickMode_doesNotModifyProxy() {
        let (handler, proxy) = makeHandler()
        handler.togglePanel()   // no composition → charPick
        let textBefore = proxy.text

        handler.sendChar("k")

        XCTAssertEqual(proxy.text, textBefore,
            "sendChar in charPick must not insert roman chars into the proxy")
    }

    func test_sendChar_inCharPickMode_firesOnRenderWithKhmerCandidates() {
        let (handler, _) = makeHandler()
        handler.togglePanel()   // → charPick

        var renderedCandidates: [String] = []
        handler.onRender = { state, _ in renderedCandidates = state.candidates }

        handler.sendChar("k")

        XCTAssertFalse(renderedCandidates.isEmpty,
            "sendChar in charPick must fire onRender with session candidates")
        XCTAssertTrue(renderedCandidates.contains("ក"),
            "candidates for 'k' in charPick must include ក; got \(renderedCandidates)")
    }

    func test_backspace_inCharPickMode_withCandidates_clearsCandidatesAndStaysInCharPick() {
        let (handler, proxy) = makeHandler()
        handler.togglePanel()   // → charPick
        handler.sendChar("k")   // loads candidates
        let textBefore = proxy.text

        var stripCleared = false
        handler.onStripClear = { stripCleared = true }

        handler.backspaceTapped()

        XCTAssertEqual(proxy.text, textBefore,
            "backspace in charPick with candidates must not delete from proxy")
        XCTAssertTrue(stripCleared,
            "backspace in charPick with candidates must clear the candidate row")
        XCTAssertEqual(handler.keyboardState, .charPick,
            "backspace in charPick must stay in charPick mode")
    }

    func test_backspace_inCharPickMode_withNoCandidates_deletesFromProxy() {
        let (handler, proxy) = makeHandler()
        proxy.insertText("ក")   // some committed text
        handler.togglePanel()   // → charPick, no candidates yet

        handler.backspaceTapped()

        XCTAssertEqual(proxy.text, "",
            "backspace in charPick with no candidates must delete from proxy")
    }

    // MARK: - Render callback

    func test_sendChar_firesOnRender() {
        let (handler, _) = makeHandler()
        var renderCount = 0
        handler.onRender = { _, _ in renderCount += 1 }

        type("nhom", into: handler)

        // Each char fires two renders: one optimistic (roman-hint update, immediate) and
        // one deferred (Rust-confirmed candidates). 4 chars × 2 = 8 total renders.
        XCTAssertEqual(renderCount, 8,
            "onRender fires twice per typed character — once optimistically, once after Rust")
    }

    // MARK: - External text change

    func test_textDidChange_whenProxyClearedExternally_clearsStrip() {
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        type("nhom", into: handler)

        var stripCleared = false
        handler.onStripClear = { stripCleared = true }

        // Simulate the host app clearing its text field (e.g. search bar ✕ button).
        proxy.text = ""
        handler.textDidChange()

        XCTAssertTrue(stripCleared,
            "strip must clear when an external change wipes the roman buffer from the text field")
    }

    // MARK: - Backspace

    func test_backspace_removesLastTypedChar() {
        let (handler, proxy) = makeHandler()
        type("nho", into: handler)
        handler.backspaceTapped()

        // After backspace the speculative "o" should be gone from the text field.
        XCTAssertFalse(proxy.text.hasSuffix("o"),
            "backspace must remove last typed roman char")
    }

    func test_backspace_afterSpace_clearsTrailingSpaceFlag() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.spaceTapped()     // commits, inserts " ", trailingSpace = true
        handler.backspaceTapped() // deletes " ", trailingSpace = false
        handler.returnTapped()    // must NOT double-delete
        handler.textDidChange()

        let text = proxy.text
        XCTAssertTrue(text.hasSuffix("\n"))
        let beforeNewline = text.unicodeScalars.dropLast()
        if let last = beforeNewline.last {
            XCTAssertTrue((0x1780...0x17FF).contains(last.value),
                "char before newline must be Khmer, not space or deleted; got \(text.debugDescription)")
        }
    }

    // MARK: - English mode

    func test_toggleEnglish_setsIsEnglishMode() {
        let (handler, _) = makeHandler()
        handler.toggleEnglish()
        XCTAssertTrue(handler.isEnglishMode)
    }

    func test_toggleEnglish_twice_clearsIsEnglishMode() {
        let (handler, _) = makeHandler()
        handler.toggleEnglish()
        handler.toggleEnglish()
        XCTAssertFalse(handler.isEnglishMode)
    }

    func test_toggleEnglish_firesOnEnglishModeChanged() {
        let (handler, _) = makeHandler()
        var received: [Bool] = []
        handler.onEnglishModeChanged = { received.append($0) }

        handler.toggleEnglish()
        handler.toggleEnglish()

        XCTAssertEqual(received, [true, false])
    }

    // MARK: - English Shift

    func test_englishShift_capitalisesOnlyTheNextLetter() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()

        handler.tapShift(now: 0)
        type("ok", into: handler)

        XCTAssertEqual(proxy.text, "Ok")
        XCTAssertEqual(handler.shiftState, .off)
    }

    func test_englishCapsLock_capitalisesUntilTurnedOff() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()

        handler.tapShift(now: 0)
        handler.tapShift(now: 0.1)
        type("ok", into: handler)
        handler.tapShift(now: 5)
        type("a", into: handler)

        XCTAssertEqual(proxy.text, "OKa")
    }

    func test_shiftChanges_areReportedSoKeycapsCanRedraw() {
        let (handler, _) = makeHandler()
        var seen: [ShiftState] = []
        handler.onShiftChanged = { seen.append($0) }
        handler.toggleEnglish()

        handler.tapShift(now: 0)
        type("ab", into: handler)

        XCTAssertEqual(seen, [.once, .off], "no report when a letter leaves Shift unchanged")
    }

    func test_leavingEnglishMode_turnsShiftOff() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()
        handler.tapShift(now: 0)
        handler.tapShift(now: 0.1)

        handler.toggleEnglish()
        handler.toggleEnglish()
        type("a", into: handler)

        XCTAssertEqual(proxy.text, "a")
    }

    func test_shift_doesNothingOutsideEnglishMode() {
        let (handler, _) = makeHandler()
        handler.tapShift(now: 0)
        XCTAssertEqual(handler.shiftState, .off)
    }

    // MARK: - English suggestions

    private final class SuggestionLog { var latest: [String] = [] }

    private func makeEnglishHandler(autoSpace: Bool = false) -> (KeyboardInputHandler, MockTextProxy, SuggestionLog) {
        let proxy = MockTextProxy()
        proxy.autoSpaceAfterInsert = autoSpace
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        let log = SuggestionLog()
        handler.onEnglishSuggestions = { log.latest = $0 }
        handler.toggleEnglish()
        return (handler, proxy, log)
    }

    func test_englishTyping_offersMostCommonCompletions() {
        let (handler, _, log) = makeEnglishHandler()
        type("th", into: handler)
        XCTAssertEqual(log.latest, ["the", "that", "this"])
    }

    func test_capitalisedEnglishWord_getsCapitalisedSuggestions() {
        let (handler, _, log) = makeEnglishHandler()
        handler.tapShift(now: 0)
        type("th", into: handler)
        XCTAssertEqual(log.latest, ["The", "That", "This"])
    }

    func test_pickingASuggestion_replacesTheWordAndAddsASpace() {
        let (handler, proxy, log) = makeEnglishHandler()
        type("hi wh", into: handler)

        handler.selectEnglishSuggestion("what")
        handler.textDidChange()

        XCTAssertEqual(proxy.text, "hi what ")
        XCTAssertEqual(log.latest, [], "a finished word leaves nothing to complete")
    }

    func test_pickingASuggestion_whereIOSAddsItsOwnSpace_leavesOneSpace() {
        let (handler, proxy, _) = makeEnglishHandler(autoSpace: true)
        type("hi wh", into: handler)

        handler.selectEnglishSuggestion("what")
        handler.textDidChange()

        XCTAssertEqual(proxy.text, "hi what ")
    }

    // On a device documentContextBeforeInput lags the keyboard's own insertions
    // until UIKit calls textDidChange(); suggestions must follow the keystrokes.
    func test_englishSuggestions_followKeystrokesWhenFieldContextLags() {
        let (handler, proxy, log) = makeEnglishHandler()
        proxy.contextLags = true

        type("th", into: handler)

        XCTAssertEqual(log.latest, ["the", "that", "this"])
    }

    func test_englishSuggestions_resyncWithTheFieldOnTextDidChange() {
        let (handler, proxy, log) = makeEnglishHandler()
        type("th", into: handler)

        proxy.text = "wh"          // the host changed the text (cursor moved, paste…)
        handler.textDidChange()

        XCTAssertEqual(log.latest, ["what", "when", "who"])
    }

    func test_englishSpace_endsTheWordAndClearsSuggestions() {
        let (handler, _, log) = makeEnglishHandler()
        type("th", into: handler)
        handler.spaceTapped()
        XCTAssertEqual(log.latest, [])
    }

    func test_englishBackspace_updatesSuggestions() {
        let (handler, _, log) = makeEnglishHandler()
        type("thq", into: handler)
        XCTAssertEqual(log.latest, [])
        handler.backspaceTapped()
        XCTAssertEqual(log.latest, ["the", "that", "this"])
    }

    func test_leavingEnglish_clearsSuggestions() {
        let (handler, _, log) = makeEnglishHandler()
        type("th", into: handler)
        handler.toggleEnglish()
        XCTAssertEqual(log.latest, [])
    }

    func test_sendChar_inEnglishMode_insertsDirectlyWithoutKhmerProcessing() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()

        handler.sendChar("a")

        XCTAssertEqual(proxy.text, "a",
            "English mode must insert roman directly; got \(proxy.text.debugDescription)")
    }

    func test_backspace_inEnglishMode_deletesDirectly() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()
        handler.sendChar("a")

        handler.backspaceTapped()

        XCTAssertEqual(proxy.text, "")
    }

    func test_space_inEnglishMode_insertsSpace() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()

        handler.spaceTapped()

        XCTAssertEqual(proxy.text, " ")
    }

    func test_return_inEnglishMode_insertsNewline() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()

        handler.returnTapped()

        XCTAssertEqual(proxy.text, "\n")
    }

    func test_isEnglishMode_persistsAfterSwitchLayer() {
        let (handler, _) = makeHandler()
        handler.toggleEnglish()

        handler.switchLayer(to: .numeric)

        XCTAssertTrue(handler.isEnglishMode,
            "switching layer must not clear English mode")
    }

    func test_sendChar_onNumericLayer_inEnglishMode_insertsDirectly() {
        let (handler, proxy) = makeHandler()
        handler.toggleEnglish()
        handler.switchLayer(to: .numeric)

        handler.sendChar("1")

        XCTAssertEqual(proxy.text, "1",
            "English mode must bypass Rust session even on numeric layer")
    }

    func test_toggleEnglish_whileComposing_leavesRomanInProxy() {
        let (handler, proxy) = makeHandler()
        type("ka", into: handler)
        let romanInProxy = proxy.text   // "ka" speculatively in the field

        handler.toggleEnglish()

        XCTAssertTrue(proxy.text.hasSuffix(romanInProxy),
            "EN toggle must not delete roman text from proxy; got \(proxy.text.debugDescription)")
    }

    func test_togglePanel_fromEnglishMode_clearsEnglishMode() {
        let (handler, _) = makeHandler()
        handler.toggleEnglish()

        handler.togglePanel()   // no composition in English mode → charPick

        XCTAssertFalse(handler.isEnglishMode,
            "✦ must exit English mode")
    }

    // MARK: - Backspace hold repeat

    // Each repeat tick calls backspaceHoldFired(): proxy.deleteBackward() only —
    // no session call. When the user lifts the finger, backspaceHoldEnded() fires
    // exactly one batched session dispatch for the chars removed from romanBuffer.

    func test_backspaceHoldFired_doesNotDispatchToSession() {
        let dispatcher = CapturingDispatcher()
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()

        handler.backspaceHoldFired()

        XCTAssertNil(dispatcher.capturedSession,
            "backspaceHoldFired must not dispatch to the session queue — only proxy.deleteBackward()")
    }

    func test_backspaceHoldFired_deletesOneCharFromProxy() {
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.focusIn()
        handler.sendChar("k")   // proxy = "k"

        handler.backspaceHoldFired()

        XCTAssertEqual(proxy.text, "",
            "backspaceHoldFired must delete one char from proxy immediately")
    }

    func test_backspaceHoldEnded_afterHoldFires_dispatchesToSession() {
        let dispatcher = CapturingDispatcher()
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()
        // sendChar puts "k" in both proxy and romanBuffer immediately (proxy insert is
        // synchronous); the session dispatch is captured but not executed.
        handler.sendChar("k")

        handler.backspaceHoldFired()   // romanBuffer = "", pendingHoldBackspaces = 1
        handler.backspaceHoldEnded()   // overwrites capturedSession with hold-end work

        XCTAssertNotNil(dispatcher.capturedSession,
            "backspaceHoldEnded must dispatch one session block after hold fires")
    }

    func test_backspaceHoldEnded_withNoHoldFires_doesNotDispatch() {
        let dispatcher = CapturingDispatcher()
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()

        handler.backspaceHoldEnded()

        XCTAssertNil(dispatcher.capturedSession,
            "backspaceHoldEnded with no hold fires must not dispatch — nothing to sync")
    }

    func test_backspaceHoldFired_pastRomanBuffer_holdEnd_doesNotDispatch() {
        let dispatcher = CapturingDispatcher()
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()
        // No typing → romanBuffer is empty; deletions are past the roman buffer

        handler.backspaceHoldFired()
        handler.backspaceHoldEnded()

        XCTAssertNil(dispatcher.capturedSession,
            "hold fires past the roman buffer must not count toward session sync")
    }

    func test_backspaceHoldFired_thenHoldEnded_rendersSessionState() {
        let (handler, _) = makeHandler()
        type("khn", into: handler)   // romanBuffer = "khn"

        var renderCount = 0
        handler.onRender = { _, _ in renderCount += 1 }

        handler.backspaceHoldFired()   // romanBuffer = "kh", no render
        handler.backspaceHoldFired()   // romanBuffer = "k",  no render
        handler.backspaceHoldEnded()   // one batched session → one render

        XCTAssertEqual(renderCount, 1,
            "backspaceHoldEnded must produce exactly one render, not one per hold fire")
    }

    func test_backspaceHoldEnded_reschedulesModelRefineForShortenedComposition() {
        let scheduler = ManualModelRefineScheduler()
        let session = KeyboardSession()
        session.setModelMode(true) // Smart refine only schedules when Smart is enabled.
        let handler = KeyboardInputHandler(
            proxy: MockTextProxy(),
            session: session,
            dispatcher: SynchronousDispatcher(),
            modelRefineScheduler: scheduler
        )
        handler.focusIn()
        type("khn", into: handler)
        XCTAssertTrue(scheduler.firePending(), "forward typing must schedule the initial Smart refinement")

        handler.backspaceHoldFired() // "khn" -> "kh"
        handler.backspaceHoldFired() // "kh" -> "k"
        handler.backspaceHoldEnded()

        XCTAssertTrue(scheduler.firePending(),
            "releasing held Backspace must schedule Smart refinement for the shortened Composition")
        XCTAssertEqual(handler.lastState?.preedit, "k")
    }

    // MARK: - Render coalescing

    func test_sendChar_skipsStaleRenderWhenNewerKeystrokeSupersedesIt() {
        let proxy = MockTextProxy()
        let dispatcher = QueueingDispatcher()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()
        var renderCount = 0
        handler.onRender = { _, _ in renderCount += 1 }

        handler.sendChar("n")   // queues onSession #1
        handler.sendChar("h")   // queues onSession #2 — supersedes #1 before it renders

        dispatcher.sessionBlocks[0]()   // runs session.sendCharacter("n"), queues onMain #1
        dispatcher.sessionBlocks[1]()   // runs session.sendCharacter("h"), queues onMain #2

        dispatcher.mainBlocks[0]()      // stale — must be skipped
        dispatcher.mainBlocks[1]()      // latest — must render

        // 2 optimistic renders (one per sendChar) + 1 deferred render (only the last
        // keystroke's deferred render survives the generation check).
        XCTAssertEqual(renderCount, 3,
            "deferred renders superseded by newer keystrokes are skipped; optimistic renders always fire")
    }

    func test_backspace_emptiesBuffer_callsStripClearBeforeRustReturns() {
        let proxy = MockTextProxy()
        let dispatcher = CapturingDispatcher()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()
        handler.sendChar("k")   // romanBuffer = "k"; CapturingDispatcher captures but does not run

        var stripCleared = false
        handler.onStripClear = { stripCleared = true }

        handler.backspaceTapped()   // romanBuffer becomes "", session block captured (not yet run)

        XCTAssertTrue(stripCleared,
            "onStripClear must fire immediately when the last roman char is deleted — before Rust returns")
    }

    func test_rapidBackspaceTaps_onlyLastDeferredRenderFires() {
        let proxy = MockTextProxy()
        let dispatcher = QueueingDispatcher()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()
        // Type "khn", flush session so lastState is set and romanBuffer = "khn"
        handler.sendChar("k"); handler.sendChar("h"); handler.sendChar("n")
        dispatcher.sessionBlocks.forEach { $0() }
        dispatcher.mainBlocks.forEach { $0() }
        dispatcher.sessionBlocks.removeAll(); dispatcher.mainBlocks.removeAll()

        var renderCount = 0
        handler.onRender = { _, _ in renderCount += 1 }

        // Rapid double backspace: "khn" → "kh" → "k" (buffer still non-empty both times)
        handler.backspaceTapped()   // queues session block #0
        handler.backspaceTapped()   // queues session block #1

        dispatcher.sessionBlocks[0]()   // sendBackspace for tap 1 → queues main block #0
        dispatcher.sessionBlocks[1]()   // sendBackspace for tap 2 → queues main block #1

        dispatcher.mainBlocks[0]()      // stale — must be skipped (generation mismatch)
        dispatcher.mainBlocks[1]()      // latest — must render

        // 2 optimistic renders (one per backspace tap) + 1 deferred render (only the last
        // backspace's deferred render survives the generation check).
        XCTAssertEqual(renderCount, 3,
            "deferred backspace renders are coalesced; optimistic renders always fire immediately")
    }

    func test_backspace_invalidatesInFlightForwardRender() {
        let proxy = MockTextProxy()
        let dispatcher = QueueingDispatcher()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.focusIn()

        handler.sendChar("k")       // queues the forward session render
        handler.backspaceTapped()   // the Composition is now empty

        dispatcher.sessionBlocks[0]() // forward result queues main render #0
        dispatcher.sessionBlocks[1]() // backspace result queues main render #1

        var renderedPreedits: [String] = []
        handler.onRender = { state, _ in renderedPreedits.append(state.preedit) }

        dispatcher.mainBlocks[0]() // stale forward result must be ignored
        dispatcher.mainBlocks[1]() // current empty-Composition result may render

        XCTAssertEqual(renderedPreedits, [""],
            "Backspace must prevent an in-flight forward result from restoring stale Composition state")
    }

    func test_forwardInput_invalidatesInFlightBackspaceRender() {
        let dispatcher = QueueingDispatcher()
        let handler = KeyboardInputHandler(
            proxy: MockTextProxy(),
            session: KeyboardSession(),
            dispatcher: dispatcher,
            modelRefineScheduler: ManualModelRefineScheduler()
        )
        handler.focusIn()

        type("kh", into: handler)
        dispatcher.sessionBlocks.forEach { $0() }
        dispatcher.mainBlocks.forEach { $0() }
        dispatcher.sessionBlocks.removeAll()
        dispatcher.mainBlocks.removeAll()

        handler.backspaceTapped() // "kh" -> "k"; queues Backspace result
        handler.sendChar("n")     // "k" -> "kn"; supersedes that result
        dispatcher.sessionBlocks[0]()
        dispatcher.sessionBlocks[1]()

        var renderedPreedits: [String] = []
        handler.onRender = { state, _ in renderedPreedits.append(state.preedit) }
        dispatcher.mainBlocks[0]() // stale Backspace result must be ignored
        dispatcher.mainBlocks[1]() // current forward result may render

        XCTAssertEqual(renderedPreedits, ["kn"],
            "forward input must prevent an in-flight Backspace result from restoring stale Composition state")
    }

    func test_backspace_reschedulesModelRefineForShortenedComposition() {
        let proxy = MockTextProxy()
        let scheduler = ManualModelRefineScheduler()
        let session = KeyboardSession()
        session.setModelMode(true) // Smart refine only schedules when Smart is enabled.
        let handler = KeyboardInputHandler(
            proxy: proxy,
            session: session,
            dispatcher: SynchronousDispatcher(),
            modelRefineScheduler: scheduler
        )
        handler.focusIn()
        type("kh", into: handler)
        XCTAssertTrue(scheduler.firePending(), "forward typing must schedule the initial Smart refinement")

        handler.backspaceTapped() // "kh" -> "k"

        XCTAssertTrue(scheduler.firePending(),
            "Backspace must schedule Smart refinement for the shortened Composition")
        XCTAssertEqual(handler.lastState?.preedit, "k")
    }

    // MARK: - Spell mode (personal words)

    private func makeSpellHandler(
        dispatcher: KeyboardDispatcher = SynchronousDispatcher(),
        hasFullAccess: Bool = true,
        store: PersonalWordsStore? = nil
    ) -> (KeyboardInputHandler, MockTextProxy, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("spell-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let proxy = MockTextProxy()
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: dispatcher)
        handler.personalWordsStore = store ?? PersonalWordsStore(directory: dir)
        handler.hasFullAccess = { hasFullAccess }
        handler.focusIn()
        return (handler, proxy, dir)
    }

    // Replaces the guess with `khmer`, key by key, the way a person would on the spelling keys.
    private func spell(_ khmer: String, in handler: KeyboardInputHandler) {
        handler.editSpelling { $0.setCursor(index: 999) }
        for _ in 0..<40 where handler.spelling?.snapshot.text.isEmpty == false {
            handler.editSpelling { $0.backspace() }
        }
        for scalar in khmer.unicodeScalars {
            handler.editSpelling { $0.press(text: String(scalar)) }
        }
    }

    func testPencilOpensSpellModeOnTheWholeComposition() {
        let (handler, _, _) = makeSpellHandler()
        var transitions: [KeyboardState] = []
        handler.onTransition = { transitions.append($0) }
        type("meyli", into: handler)

        handler.openSpellMode()

        XCTAssertEqual(handler.keyboardState, .spell)
        XCTAssertEqual(transitions.last, .spell)
        XCTAssertEqual(handler.spelling?.target.roman, "meyli")
        XCTAssertNil(handler.spelling?.target.segmentIndex)
        XCTAssertEqual(handler.spelling?.snapshot.text.isEmpty, false, "the guess is prefilled")
    }

    func testSaveWithoutFullAccessStaysInSpellMode() throws {
        let (handler, proxy, dir) = makeSpellHandler(hasFullAccess: false)
        type("meyli", into: handler)
        handler.openSpellMode()
        spell("ម៉ីលិ", in: handler)

        handler.saveSpelling()

        XCTAssertEqual(handler.keyboardState, .spell, "Save without Full Access keeps the person spelling")
        XCTAssertEqual(handler.spelling?.notice, SpellCopy.needsFullAccess)
        XCTAssertEqual(handler.spelling?.snapshot.text, "ម៉ីលិ", "the spelling is kept")
        XCTAssertEqual(proxy.text, "meyli", "nothing is committed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("personal_words.tsv").path))
    }

    func testSaveWhenTheStoreWriteFailsStaysInSpellMode() {
        struct DiskFull: Error {}
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spell-fail-\(UUID().uuidString)")
        let failing = PersonalWordsStore(directory: dir, write: { _, _ in throw DiskFull() })
        let (handler, proxy, _) = makeSpellHandler(store: failing)
        type("meyli", into: handler)
        handler.openSpellMode()
        spell("ម៉ីលិ", in: handler)

        handler.saveSpelling()

        XCTAssertEqual(handler.keyboardState, .spell)
        XCTAssertEqual(handler.spelling?.notice, SpellCopy.saveFailed, "Full Access is on: the write itself failed")
        XCTAssertEqual(handler.spelling?.notice, "មិនអាចរក្សាទុកបាន")
        XCTAssertEqual(proxy.text, "meyli")
    }

    func testSavingASpelledWordCommitsItAndRanksItFirstNextTime() throws {
        let (handler, proxy, dir) = makeSpellHandler()
        var spellClosed = false
        handler.onSpellChanged = { if $0 == nil { spellClosed = true } }
        type("meyli", into: handler)
        handler.openSpellMode()
        spell("ម៉ីលិ", in: handler)

        handler.saveSpelling()
        handler.textDidChange()

        XCTAssertNil(handler.spelling)
        XCTAssertTrue(spellClosed)
        XCTAssertEqual(handler.keyboardState, .qwerty)
        XCTAssertEqual(proxy.text, "ម៉ីលិ", "Save replaces the roman with the spelled word")
        XCTAssertEqual(
            try String(contentsOf: dir.appendingPathComponent("personal_words.tsv"), encoding: .utf8),
            "meyli\tម៉ីលិ\n"
        )

        handler.spaceTapped()
        type("meyli", into: handler)
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.text, "ម៉ីលិ")
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.personal, true, "the saved word carries ★")
        XCTAssertTrue(StripPresentationSpec.stripShowsPersonal(state: handler.lastState!))

        handler.spaceTapped()
        XCTAssertEqual(proxy.text, "ម៉ីលិ ម៉ីលិ")
    }

    func testCancelLeavesSpellModeWithNothingSaved() {
        let (handler, proxy, dir) = makeSpellHandler()
        type("meyli", into: handler)
        handler.openSpellMode()
        spell("ម៉ីលិ", in: handler)

        handler.cancelSpelling()

        XCTAssertNil(handler.spelling)
        XCTAssertEqual(handler.keyboardState, .qwerty)
        XCTAssertEqual(proxy.text, "meyli", "back to the guess, still composing")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("personal_words.tsv").path))
    }

    func testSpellingATappedSegmentKeepsThePhraseComposing() {
        let (handler, proxy, _) = makeSpellHandler()
        type("khnhomtov", into: handler)
        handler.chipTapped(at: 1)
        handler.chipTapped(at: 1)
        XCTAssertEqual(handler.lastState?.segmentEditActive, true)

        handler.openSpellMode()
        XCTAssertEqual(handler.spelling?.target.segmentIndex, 1)
        XCTAssertEqual(handler.spelling?.target.roman, "tov")
        spell("ទៅៗ", in: handler)
        handler.saveSpelling()

        XCTAssertNil(handler.spelling)
        XCTAssertEqual(handler.lastState?.segmentEditActive, false, "Segment Edit Mode ends")
        XCTAssertEqual(handler.lastState?.segments[1].output, "ទៅៗ")
        XCTAssertFalse(proxy.text.isEmpty, "the phrase is still composing")
        XCTAssertFalse(proxy.text.contains("ទៅ"), "nothing Khmer is committed yet")
    }

    func testSpellTargetIsDroppedWhenTheFieldWasClearedBeforeItArrived() {
        let dispatcher = QueueingDispatcher()
        let (handler, proxy, _) = makeSpellHandler(dispatcher: dispatcher)
        func drain() {
            while !dispatcher.sessionBlocks.isEmpty || !dispatcher.mainBlocks.isEmpty {
                if !dispatcher.sessionBlocks.isEmpty { dispatcher.sessionBlocks.removeFirst()() }
                else { dispatcher.mainBlocks.removeFirst()() }
            }
        }
        drain()
        type("meyli", into: handler)
        drain()

        handler.openSpellMode()
        dispatcher.sessionBlocks.removeFirst()()   // the target is computed …
        proxy.text = ""                            // … the host clears its field …
        handler.textDidChange()
        drain()                                    // … then the target reaches main

        XCTAssertNil(handler.spelling, "nothing is composing any more, so ✎ opens nothing")
        XCTAssertEqual(handler.keyboardState, .qwerty)
    }

    func testAnExternalClearClosesSpellMode() {
        let (handler, proxy, _) = makeSpellHandler()
        type("meyli", into: handler)
        handler.openSpellMode()
        XCTAssertNotNil(handler.spelling)

        proxy.text = ""
        handler.textDidChange()

        XCTAssertNil(handler.spelling)
        XCTAssertEqual(handler.keyboardState, .qwerty)
    }

    func testFocusOutClosesSpellMode() {
        let (handler, _, _) = makeSpellHandler()
        type("meyli", into: handler)
        handler.openSpellMode()

        handler.focusOut()

        XCTAssertNil(handler.spelling)
        XCTAssertEqual(handler.keyboardState, .qwerty)
    }

    func testPickingASubscriptPartArmsCoengAndOpensItsTab() {
        let (handler, _, _) = makeSpellHandler()
        type("srey", into: handler)
        handler.openSpellMode()
        spell("ស្រី", in: handler)
        handler.editSpelling { $0.selectSyllable(index: 0) }
        guard let parts = handler.spelling?.snapshot.parts,
              let sub = parts.firstIndex(where: { $0.hasPrefix("\u{17D2}") }) else {
            return XCTFail("ស្រី must split into parts with a subscript; got \(String(describing: handler.spelling?.snapshot.parts))")
        }
        handler.editSpelling { $0.setTab(tab: 1) }

        handler.selectSpellPart(at: sub)

        XCTAssertEqual(handler.spelling?.snapshot.coengArmed, true)
        XCTAssertEqual(handler.spelling?.snapshot.tab, 0)
    }

    func testSavedWordsReachTheSession() {
        let (handler, _, _) = makeSpellHandler()
        handler.setPersonalWords([PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        type("meyli", into: handler)
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.text, "ម៉ីលិ")
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.personal, true)
    }

    // MARK: - Next-word row

    // The pair ខ្ញុំ → ទៅ, from the learned-words fixtures.
    private let firstWord = "ខ្ញុំ"
    private let nextWord = "ទៅ"

    // A handler whose emitted rows land in `rows`.
    private func makeNextWordHandler(
        _ proxy: MockTextProxy = MockTextProxy()
    ) -> (KeyboardInputHandler, MockTextProxy, RowLog) {
        let handler = KeyboardInputHandler(proxy: proxy, session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        let rows = RowLog()
        handler.onNextWordRow = { rows.all.append($0) }
        handler.focusIn()
        return (handler, proxy, rows)
    }

    private func isRowForFirstWord(_ row: IosNextWordRow?) -> Bool {
        row?.kind == .next && row?.items.contains { $0.text == "ចង់" } == true
    }

    func test_commit_emitsNextWordRow_forCommittedWord() {
        let (handler, _, rows) = makeNextWordHandler()
        type("nhom", into: handler)

        handler.spaceTapped()

        XCTAssertTrue(isRowForFirstWord(rows.last), "the row after ខ្ញុំ; got \(String(describing: rows.last))")
    }

    func test_stripTapCommit_emitsNextWordRow() {
        let (handler, _, rows) = makeNextWordHandler()
        type("nhom", into: handler)

        handler.commitComposition()

        XCTAssertTrue(isRowForFirstWord(rows.last), "the row after ខ្ញុំ; got \(String(describing: rows.last))")
    }

    // Khmer is written without spaces between words: Space while a word is typed commits it and
    // adds nothing; Space with nothing typed types a real space.
    func test_space_whileComposing_commitsTheKhmerWithNoSpace() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)

        handler.spaceTapped()

        XCTAssertEqual(proxy.text, "ខ្ញុំ")
    }

    func test_space_withNothingTyped_typesARealSpace() {
        let (handler, proxy) = makeHandler()
        type("nhom", into: handler)
        handler.spaceTapped()

        handler.spaceTapped()

        XCTAssertEqual(proxy.text, "ខ្ញុំ ")
    }

    // A space the person typed stays when a prediction goes in after it.
    func test_acceptPrediction_afterATypedSpace_keepsTheSpace() {
        let (handler, proxy, _) = makeNextWordHandler()
        type("nhom", into: handler)
        handler.spaceTapped()
        handler.spaceTapped()

        handler.acceptPrediction(nextWord)

        XCTAssertEqual(proxy.text, "ខ្ញុំ ទៅ")
    }

    func test_acceptPrediction_afterSpaceCommit_joinsWithoutSpace() {
        let (handler, proxy, rows) = makeNextWordHandler()
        type("nhom", into: handler)
        handler.spaceTapped()

        handler.acceptPrediction(nextWord)

        XCTAssertEqual(proxy.text, "ខ្ញុំទៅ")
        XCTAssertEqual(rows.last, handler.session.nextWordRow(), "the row after the accepted word")
        XCTAssertEqual(rows.last?.items.isEmpty, false, "the row after the accepted word has words")
        XCTAssertTrue(handler.session.learnedWordsTsv().contains("p\t\(firstWord)\t\(nextWord)\t"),
            "the accepted word is learned after ខ្ញុំ; got \(handler.session.learnedWordsTsv().debugDescription)")
    }

    func test_acceptPrediction_whenTheSpaceIsGone_deletesNothing() {
        let (handler, proxy, _) = makeNextWordHandler()
        type("nhom", into: handler)
        handler.spaceTapped()
        proxy.text = firstWord             // the app took the space out

        handler.acceptPrediction(nextWord)

        XCTAssertEqual(proxy.text, "ខ្ញុំទៅ")
    }

    func test_spaceWhilePredictionsShow_typesSpace() {
        let (handler, proxy, _) = makeNextWordHandler()
        type("nhom", into: handler)
        handler.spaceTapped()
        handler.acceptPrediction(nextWord)

        handler.spaceTapped()

        XCTAssertEqual(proxy.text, "ខ្ញុំទៅ ")

        let (enter, enterProxy, _) = makeNextWordHandler()
        type("nhom", into: enter)
        enter.spaceTapped()
        enter.acceptPrediction(nextWord)

        enter.returnTapped()

        XCTAssertEqual(enterProxy.text, "ខ្ញុំទៅ\n")
    }

    func test_secureField_commit_learnsNothing() {
        let secure = MockTextProxy()
        secure.allowsLearning = false
        let (handler, _, _) = makeNextWordHandler(secure)
        handler.keyboardWillAppear()
        type("nhom", into: handler)

        handler.spaceTapped()
        handler.acceptPrediction(nextWord)

        XCTAssertEqual(handler.session.learnedWordsTsv(), "")
        XCTAssertFalse(handler.session.takeLearnedChanged())

        let (plain, _, _) = makeNextWordHandler()
        plain.keyboardWillAppear()
        type("nhom", into: plain)
        plain.spaceTapped()
        XCTAssertNotEqual(plain.session.learnedWordsTsv(), "", "an ordinary field learns the word")
    }

    func test_textDidChange_followsTheFieldsLearningGate() {
        let field = MockTextProxy()
        let (handler, _, _) = makeNextWordHandler(field)
        handler.keyboardWillAppear()
        XCTAssertTrue(handler.session.learningEnabled())

        // Focus moves to a password-type field without the keyboard hiding.
        field.allowsLearning = false
        handler.textDidChange()
        XCTAssertFalse(handler.session.learningEnabled(), "a password field learns nothing")

        type("nhom", into: handler)
        handler.spaceTapped()
        XCTAssertEqual(handler.session.learnedWordsTsv(), "")

        // Focus moves back to an ordinary field.
        field.allowsLearning = true
        handler.textDidChange()
        XCTAssertTrue(handler.session.learningEnabled())
    }

    func test_laggingContext_commitRowUsesSessionContext() {
        let lagging = MockTextProxy()
        lagging.contextLags = true
        let (handler, _, rows) = makeNextWordHandler(lagging)
        type("nhom", into: handler)

        handler.spaceTapped()

        XCTAssertTrue(isRowForFirstWord(rows.last), "the row after ខ្ញុំ; got \(String(describing: rows.last))")

        // A strip tap: the lagging context still reads the field before the Khmer went in.
        let strip = MockTextProxy()
        strip.contextLags = true
        let (stripHandler, _, stripRows) = makeNextWordHandler(strip)
        type("nhom", into: stripHandler)

        stripHandler.commitComposition()

        XCTAssertTrue(isRowForFirstWord(stripRows.last), "the row after ខ្ញុំ; got \(String(describing: stripRows.last))")
    }

    func test_emptyField_appear_emitsWaysToStart() {
        let (handler, _, rows) = makeNextWordHandler()

        handler.keyboardWillAppear()

        XCTAssertEqual(rows.last?.kind, .start)
        XCTAssertFalse(rows.last?.items.isEmpty ?? true)
    }

    func test_textDidChange_withNothingComposing_followsTheCaret() {
        let (handler, proxy, rows) = makeNextWordHandler()
        proxy.text = firstWord

        handler.textDidChange()

        XCTAssertTrue(isRowForFirstWord(rows.last), "the row after ខ្ញុំ; got \(String(describing: rows.last))")
    }

    func test_textDidChange_whileComposing_emitsNoRow() {
        let (handler, _, rows) = makeNextWordHandler()
        type("nhom", into: handler)

        handler.textDidChange()

        XCTAssertTrue(rows.all.isEmpty)
    }

    func test_englishMode_emitsNoRow() {
        let (handler, proxy, rows) = makeNextWordHandler()
        handler.toggleEnglish()
        proxy.text = firstWord

        handler.textDidChange()
        handler.spaceTapped()

        XCTAssertTrue(rows.all.isEmpty)
    }

    func test_appear_afterTheFileLoads_rowListsTheLearnedOpenerFirst() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-words-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let writer = LearnedWordsStore(directory: dir)
        _ = writer.load()
        XCTAssertNil(writer.save("p\t<s>\t\(nextWord)\t9\n"))
        let io = BlockQueue()
        let (handler, _, rows) = makeNextWordHandler()
        handler.learnedWords = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: io.run)

        handler.keyboardWillAppear()
        XCTAssertNotEqual(rows.last?.items.first?.text, nextWord, "the file is still on the file queue")
        io.drain()

        XCTAssertEqual(rows.last?.kind, .start)
        XCTAssertEqual(rows.last?.items.first, IosNextWordItem(text: nextWord, learned: true),
            "the row after the load lists the learned opener first; got \(String(describing: rows.last))")
    }

    func test_commit_savesTheLearnedWordsOnTheFileQueue() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-words-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LearnedWordsStore(directory: dir)
        let io = BlockQueue()
        let (handler, _, _) = makeNextWordHandler()
        handler.learnedWords = LearnedWordsSync(store: store, io: io.run)
        handler.keyboardWillAppear()
        io.drain()                         // the first look at the file
        type("nhom", into: handler)

        handler.spaceTapped()

        XCTAssertEqual(io.blocks.count, 1, "the save waits on the file queue")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        io.drain()
        XCTAssertEqual(try String(contentsOf: store.fileURL, encoding: .utf8), handler.session.learnedWordsTsv())
    }

    // MARK: - Forget card

    private func learnedItem(_ row: IosNextWordRow?) -> IosNextWordItem? {
        row?.items.first { $0.text == nextWord && $0.learned }
    }

    // A row for ខ្ញុំ that lists the learned ទៅ.
    private func makeLearnedRowHandler() -> (KeyboardInputHandler, MockTextProxy, RowLog) {
        let (handler, proxy, rows) = makeNextWordHandler()
        handler.session.setLearnedWords("p\t\(firstWord)\t\(nextWord)\t3\n")
        proxy.text = firstWord
        handler.refreshNextWordRow()
        XCTAssertNotNil(learnedItem(rows.last), "the row lists the learned word; got \(String(describing: rows.last))")
        return (handler, proxy, rows)
    }

    func test_forgetLearned_dropsThePairFromTheRow_andRestorePutsItBack() {
        let (handler, _, rows) = makeLearnedRowHandler()
        var reported: [IosForgottenPair?] = []

        handler.forgetLearned(nextWord) { reported.append($0) }

        XCTAssertEqual(reported, [IosForgottenPair(previous: firstWord, word: nextWord, count: 3)])
        XCTAssertNil(learnedItem(rows.last), "the row after the forget; got \(String(describing: rows.last))")
        XCTAssertFalse(handler.session.learnedWordsTsv().contains("p\t\(firstWord)\t\(nextWord)\t"))

        handler.restoreLearned(reported[0]!)

        XCTAssertNotNil(learnedItem(rows.last), "Undo puts the word back; got \(String(describing: rows.last))")
    }

    func test_forgetLearned_aBuiltinWord_reportsNothing() {
        let (handler, _, _) = makeLearnedRowHandler()
        var reported: [IosForgottenPair?] = []

        handler.forgetLearned("ចង់") { reported.append($0) }

        XCTAssertEqual(reported, [nil])
    }

    func test_forgetSaved_dropsTheStar_andRestoreBringsItBack() throws {
        let (handler, _, dir) = makeSpellHandler()
        let store = PersonalWordsStore(directory: dir)
        let word = PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")
        handler.personalWordsStore = store
        handler.setPersonalWords(try store.add(roman: word.roman, khmer: word.khmer))
        type("meyli", into: handler)
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.personal, true)
        let io = BlockQueue()
        handler.personalWordsIO = io.run
        var reported: [PersonalWordsRemoval?] = []

        handler.forgetSaved(word) { reported.append($0) }

        XCTAssertTrue(reported.isEmpty, "the file is written on the io queue")
        io.drain()
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.first??.removed.map(\.word), [word])
        XCTAssertEqual(store.load(), [])
        XCTAssertFalse(handler.lastState?.phraseCandidates.contains { $0.personal } ?? true,
            "the ★ goes; got \(String(describing: handler.lastState?.phraseCandidates))")

        handler.restoreSaved(reported[0]!)
        io.drain()

        XCTAssertEqual(store.load(), [word])
        XCTAssertEqual(handler.lastState?.phraseCandidates.first?.personal, true, "Undo brings the ★ back")
    }

    func test_forgetSaved_withoutFullAccess_reportsNothing_andKeepsTheFile() throws {
        let (handler, _, dir) = makeSpellHandler(hasFullAccess: false)
        let store = PersonalWordsStore(directory: dir)
        let word = PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")
        handler.personalWordsStore = store
        try store.add(roman: word.roman, khmer: word.khmer)
        handler.personalWordsIO = { $0() }
        var reported: [PersonalWordsRemoval?] = []

        handler.forgetSaved(word) { reported.append($0) }

        XCTAssertEqual(reported.count, 1)
        XCTAssertNil(reported.first!)
        XCTAssertEqual(store.load(), [word])
    }

    func test_forgetSaved_whenTheWriteFails_reportsNothing() throws {
        let (handler, _, dir) = makeSpellHandler()
        let word = PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")
        try PersonalWordsStore(directory: dir).add(roman: word.roman, khmer: word.khmer)
        handler.personalWordsStore = PersonalWordsStore(directory: dir) { _, _ in throw CocoaError(.fileWriteNoPermission) }
        handler.personalWordsIO = { $0() }
        var reported: [PersonalWordsRemoval?] = []

        handler.forgetSaved(word) { reported.append($0) }

        XCTAssertEqual(reported.count, 1)
        XCTAssertNil(reported.first!)
    }
}

// The rows a handler emitted, oldest first.
final class RowLog {
    var all: [IosNextWordRow] = []
    var last: IosNextWordRow? { all.last }
}

// A file queue a test runs by hand.
final class BlockQueue {
    var blocks: [() -> Void] = []
    func run(_ block: @escaping () -> Void) { blocks.append(block) }
    func drain() {
        while !blocks.isEmpty { blocks.removeFirst()() }
    }
}

// MARK: - Test Doubles

/// Queues session/main blocks without executing them, preserving call order.
/// Lets tests simulate overlapping in-flight dispatches (e.g. two sendChar
/// calls racing) and fire them in any order to test staleness handling.
final class QueueingDispatcher: KeyboardDispatcher {
    var sessionBlocks: [() -> Void] = []
    var mainBlocks: [() -> Void] = []

    func onSession(_ work: @escaping () -> Void) {
        sessionBlocks.append(work)
    }

    func onMain(_ work: @escaping () -> Void) {
        mainBlocks.append(work)
    }
}

private final class ManualModelRefineTask: ModelRefineTask {
    private(set) var isCancelled = false
    let block: () -> Void

    init(block: @escaping () -> Void) { self.block = block }
    func cancel() { isCancelled = true }
}

private final class ManualModelRefineScheduler: ModelRefineScheduler {
    private var pending: [ManualModelRefineTask] = []

    func schedule(after _: TimeInterval, block: @escaping () -> Void) -> ModelRefineTask {
        let task = ManualModelRefineTask(block: block)
        pending.append(task)
        return task
    }

    @discardableResult
    func firePending() -> Bool {
        guard let index = pending.firstIndex(where: { !$0.isCancelled }) else { return false }
        let task = pending.remove(at: index)
        task.block()
        return true
    }
}
