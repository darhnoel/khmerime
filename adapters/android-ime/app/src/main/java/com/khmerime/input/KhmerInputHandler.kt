package com.khmerime.input

// KhmerInputHandler
// =================
// Pure Kotlin input logic: every key tap goes through the Rust session and the
// render state drives all text-proxy operations. Mirrors iOS KeyboardInputHandler.
//
// Roman buffer pattern (same as iOS):
//   1. Each letter is speculatively inserted into the proxy as roman text.
//   2. On commit (Enter / Space): delete the roman around the app's caret, insert Khmer.
//   3. romanBuffer and romanCursor track the speculative chars in the field and
//      where the app's caret sits among them.

class KhmerInputHandler(
    private val proxy: TextProxy,
    private val session: KhmerImeSession,
    // Shared by every handler on the same session, so session work stays in order across fields.
    private val dispatcher: KhmerDispatcher,
    private val englishCompletions: (String) -> List<String> = { EnglishSuggest.completions(it) },
    // Shared by every handler in the process, so English stays on from one field to the next.
    private val languageMode: LanguageMode = LanguageMode(),
) {

    private var romanBuffer = ""

    // Where the next typed letter goes inside the roman (a char index), or null when it goes at
    // the end. The field holds the whole roman with the app's caret at this index, so a letter or
    // ⌫ there is the plain field edit. Mirrors the session's roman cursor.
    var romanCursor: Int? = null
        private set

    // The roman of the word being typed; empty when nothing is composing.
    val composingRoman: String get() = romanBuffer

    // Nothing of the keyboard's own is in the field or on its way there.
    val isSettled: Boolean get() = romanBuffer.isEmpty() && commitsInFlight == 0
    private var lastState: KhmerRenderState? = null

    // Debounced, off-hot-path model refine (Smart mode only). Renders through the
    // same `render` path so a refined result updates the strip/preview.
    private val modelRefiner = ModelRefiner(session, dispatcher) { state -> render(state) }

    // Deferred path: fast typing appends roman without the expensive per-key candidate
    // decode. Instead each keystroke keeps the last suggestions and (re)schedules one decode
    // that runs once typing pauses (RECOMPUTE_DEBOUNCE_MS). See ModelRefiner for the
    // same debounce+revision guard shape.
    private val recomputer = ModelRefiner(
        session,
        dispatcher,
        debounceMs = RECOMPUTE_DEBOUNCE_MS,
        op = { s, _ -> s.recomputeNow() },
    ) { state ->
        decodePending = false
        render(state)
        // The decode has landed; in Smart mode refine it once (still off the hot path).
        if (romanBuffer.isNotEmpty() && session.isModelMode()) modelRefiner.schedule(romanBuffer)
    }

    // Counts how many roman-buffer chars were deleted by backspaceHoldFired()
    // without a matching session call. backspaceHoldEnded() drains this with
    // one batched session block, then resets to 0.
    private var pendingHoldBackspaces = 0

    // True while a deferred keystroke waits for `recomputer`: the session's candidates are older
    // than the roman until then. Set when the key is sent, before its session work runs.
    private var decodePending = false

    // Commits still on the session queue: their roman has left the field and their Khmer has not
    // landed yet.
    private var commitsInFlight = 0

    // Numbers the commits, so a landing knows which commit it is.
    private var commitsIssued = 0

    // Roman that EN left in the field as text while commits were still on their way, each with the
    // number of the last commit issued before it. The text sits after that commit's place, so
    // every landing up to that commit moves it behind the Khmer.
    private val leftAsText = ArrayDeque<Pair<Int, String>>()

    var keyboardState: KeyboardState = if (languageMode.isEnglish) KeyboardState.English else KeyboardState.Qwerty
        private set

    // What Enter does in the current host field, set from the field's Editor
    // Action by KhmerInputMethodService. Defaults to a plain newline so fields
    // with no action (and tests) behave as before. See CONTEXT.md "Editor Action".
    var enterBehavior: EnterBehavior = EnterBehavior.Newline

    var onRender: ((KhmerRenderState) -> Unit)? = null
    // Fired when a deferred keystroke is pending its decode. Carries the live roman
    // so the UI can update it without discarding the last decoded suggestion rows.
    var onPendingDecode: ((String) -> Unit)? = null
    var onTransition: ((KeyboardState) -> Unit)? = null
    var onSuggestCharacterReset: (() -> Unit)? = null
    // Fired when English-mode Shift turns on/off/locks, so keycaps can redraw.
    var onShiftChange: ((ShiftState) -> Unit)? = null

    private val shift = ShiftLatch()

    // English mode: completions for the word before the cursor, refreshed after
    // every English edit. Empty list = nothing to suggest (or English mode left).
    var onEnglishSuggestions: ((List<String>) -> Unit)? = null
    val shiftState: ShiftState get() = shift.state

    // The next-word row: after each commit and accepted prediction, on focus, and when the caret
    // moves with nothing composing.
    var onNextWordRow: ((NextWordRow) -> Unit)? = null

    // The text before the caret (the Forget card compares it to see whether the context moved).
    val textBeforeCaret: String? get() = proxy.textBeforeCursor

    // ── Lifecycle ─────────────────────────────────────────────────────────────

    fun focusIn() {
        // Behind the previous field's work on the same session queue. The session is shared, so ✦
        // left on in that field ends here.
        dispatcher.onSession {
            session.exitCharPick()
            val state = session.focusIn()
            dispatcher.onMain {
                render(state)
                refreshEnglishSuggestions()
            }
        }
        refreshNextWordRow()
    }

    fun focusOut() {
        modelRefiner.cancel()
        recomputer.cancel()
        // Behind a commit still queued, so its Khmer is not lost to the reset.
        dispatcher.onSession { session.focusOut() }
    }

    // Called by the service on onUpdateSelection — an external/host change to the
    // field (search-box ✖, select-all + delete, tap elsewhere). If we have a live
    // roman buffer but the text before the cursor no longer ends with it, the
    // field was cleared/changed outside the keyboard: reset the composition and
    // clear the suggestion strip. Mirrors iOS KeyboardInputHandler.textDidChange.
    // With nothing composing, the caret may have moved to another word: the next-word row follows.
    fun externalTextDidChange() {
        if (romanBuffer.isEmpty()) {
            refreshNextWordRow()
            return
        }
        // The app's caret sits at the roman cursor, so if the field wasn't changed externally the
        // roman before the cursor ends the text before the caret and the rest starts the text
        // after it. A field that cannot report the text after the caret gets the first check only.
        val cursor = romanCursor ?: romanBuffer.length
        val before = proxy.textBeforeCursor ?: ""
        val rest = romanBuffer.substring(cursor)
        val after = if (rest.isEmpty()) "" else proxy.textAfterCursor
        if (before.endsWith(romanBuffer.substring(0, cursor)) && (after == null || after.startsWith(rest))) return
        // External clear/change: reset composition + strip.
        romanBuffer = ""
        romanCursor = null
        modelRefiner.cancel()
        recomputer.cancel()
        dispatcher.onSession {
            session.processEnter()               // flush/reset the session composition
            dispatcher.onMain {
                render(KhmerRenderState())        // empty strip: no candidates/preedit/segments
                if (keyboardState == KeyboardState.SuggestCharacter) {
                    dispatcher.onSession { session.exitCharPick() }
                    transitionTo(KeyboardState.Qwerty)
                }
            }
        }
    }

    // ── Key actions ───────────────────────────────────────────────────────────

    // A new physical character gesture means typing has not paused yet. Cancel a
    // decode scheduled by the previous ACTION_UP before it can render suggestion
    // rows underneath the finger that is now held down. The accepted ACTION_UP
    // will schedule a fresh decode for the latest Roman buffer.
    fun keyTouchBegan() {
        recomputer.cancel()
        modelRefiner.cancel()
    }

    // Idle-tray characters are already final Khmer glyphs. Insert them directly;
    // routing them through Roman transliteration would incorrectly start a composition.
    fun insertQuickAccess(text: String) {
        if (romanBuffer.isNotEmpty()) return
        afterPendingCommits { proxy.insertText(text) }
    }

    fun sendLiteralKeycap(text: String) {
        if (keyboardState == KeyboardState.English ||
            keyboardState == KeyboardState.SuggestCharacter ||
            romanBuffer.isEmpty()
        ) {
            afterPendingCommits {
                proxy.insertText(text)
                refreshEnglishSuggestions()
            }
            return
        }
        commitComposition(suffix = text)
    }

    fun sendChar(ch: String) {
        if (keyboardState == KeyboardState.English) {
            val text = shift.apply(ch)
            updateShift { shift.letterTyped() }
            afterPendingCommits {
                proxy.insertText(text)
                refreshEnglishSuggestions()
            }
            return
        }
        if (keyboardState == KeyboardState.SuggestCharacter) {
            dispatcher.onSession {
                val state = session.processCharacter(ch)
                // ✦ may have ended while the lookup ran.
                dispatcher.onMain { if (keyboardState == KeyboardState.SuggestCharacter) render(state) }
            }
            return
        }
        if (keyboardState == KeyboardState.Panel) transitionTo(KeyboardState.Qwerty)
        if (lastState?.segmentEditActive == true) {
            // Segment Edit Mode rewrites one segment inside the composition, so the key
            // is not appended to the field; render() puts the session's roman there. The
            // session decodes only that segment, so the eager call stays cheap.
            dispatcher.onSession {
                val state = session.processCharacter(ch)
                dispatcher.onMain { render(state) }
            }
            return
        }
        // A standalone single-keycap char (digit/symbol on the "123"/"#+=" layer) does not compose:
        // it auto-commits to its own Khmer form (e.g. "1" -> "១"). Inserting the raw key
        // optimistically would paint the Latin glyph, then the deferred call deletes it and inserts
        // the Khmer one — a visible flicker. Skip the optimistic insert for it; the deferred commit
        // inserts the final glyph once (deleteBackward(0) below is a no-op). Only when it is
        // standalone (romanBuffer empty) — a digit mid-composition is part of the buffer and still
        // inserts optimistically. `isSingleKeycap` mirrors Rust `is_single_keycap_char`; the two
        // must change together, and `romanBuffer.isEmpty()` mirrors its `composition_raw.len()==1`
        // auto-commit condition.
        val cursor = romanCursor
        if (cursor != null) {
            // Mid-roman: the letter goes in at the app's caret, which sits at the cursor. The
            // session inserts at its own cursor in step.
            proxy.insertText(ch)
            romanBuffer = romanBuffer.substring(0, cursor) + ch + romanBuffer.substring(cursor)
            romanCursor = cursor + 1
        } else if (!(romanBuffer.isEmpty() && isSingleKeycap(ch))) {
            proxy.insertText(ch)
            romanBuffer += ch
        }
        // Deferred path: append the roman WITHOUT the per-key candidate decode (the
        // 300–800 ms cost that made fast typing churn). Update the roman immediately and
        // let `recomputer` run the decode once typing pauses. Single-keycap auto-commit
        // (digit/symbol) still comes back from the deferred call and is applied at once.
        onPendingDecode?.invoke(romanBuffer)
        if (romanBuffer.isNotEmpty()) decodePending = true
        dispatcher.onSession {
            val state = session.processCharacterDeferred(ch)
            dispatcher.onMain {
                val committed = state.commitText
                if (committed != null && committed.isNotEmpty()) {
                    // For a standalone single-keycap the raw key was never optimistically inserted,
                    // so there is nothing to delete (romanBuffer is empty); only replace the
                    // optimistic roman when we actually inserted one.
                    deleteRomanInField()
                    proxy.insertText(committed)
                    romanBuffer = ""
                    romanCursor = null
                    recomputer.cancel()
                    decodePending = false
                    render(state)
                    return@onMain
                }
                if (romanBuffer.isNotEmpty()) {
                    decodePending = true
                    recomputer.schedule(romanBuffer)
                }
            }
        }
    }

    fun sendBackspace() {
        // A selection deletes as a whole, regardless of mode. deleteSurroundingText
        // (what deleteBackward uses) does not touch a selection, so bulk-delete of
        // selected text was a no-op before this. Also drop any speculative roman
        // buffer, since the field state we tracked is gone.
        if (proxy.selectedText != null) {
            proxy.deleteSelection()
            if (romanBuffer.isNotEmpty()) {
                romanBuffer = ""
                romanCursor = null
                dispatcher.onSession {
                    val state = session.processBackspace()
                    dispatcher.onMain { render(state) }
                }
            }
            return
        }
        if (keyboardState == KeyboardState.English) {
            afterPendingCommits {
                proxy.deleteBackward()
                refreshEnglishSuggestions()
            }
            return
        }
        if (keyboardState == KeyboardState.SuggestCharacter) {
            val current = lastState
            if (current != null && current.candidates.isNotEmpty()) {
                dispatcher.onSession {
                    session.enterCharPick()
                    dispatcher.onMain {
                        // ✦ may have ended while the reset ran.
                        if (keyboardState != KeyboardState.SuggestCharacter) return@onMain
                        lastState = null
                        onSuggestCharacterReset?.invoke()
                    }
                }
            } else {
                proxy.deleteBackward()
            }
            return
        }
        if (romanCursor != null) {
            // Mid-roman: delete the letter before the cursor; at the start there is none.
            if (!deleteBeforeCursor()) return
        } else if (romanBuffer.isNotEmpty()) {
            romanBuffer = romanBuffer.dropLast(1)
            proxy.deleteBackward()
        } else {
            afterPendingCommits { proxy.deleteBackward() }
        }
        // Drop any deferred decode from prior keystrokes so its stale result can't
        // land after this backspace's fresh decode.
        recomputer.cancel()
        decodePending = false
        dispatcher.onSession {
            val state = session.processBackspace()
            dispatcher.onMain { render(state) }
        }
    }

    fun backspaceHoldFired() {
        if (keyboardState == KeyboardState.English) {
            afterPendingCommits {
                proxy.deleteBackward()
                refreshEnglishSuggestions()
            }
            return
        }
        if (keyboardState == KeyboardState.SuggestCharacter) {
            proxy.deleteBackward()
            return
        }
        if (romanCursor != null) {
            // Mid-roman: the hold stops at the start of the roman.
            if (deleteBeforeCursor()) pendingHoldBackspaces++
            return
        }
        if (romanBuffer.isNotEmpty()) {
            romanBuffer = romanBuffer.dropLast(1)
            pendingHoldBackspaces++
        }
        proxy.deleteBackward()
        // No session dispatch — backspaceHoldEnded() batches them all at once.
    }

    fun backspaceHoldEnded() {
        val count = pendingHoldBackspaces
        pendingHoldBackspaces = 0
        if (count <= 0) return
        dispatcher.onSession {
            var state: KhmerRenderState? = null
            repeat(count) { state = session.processBackspace() }
            val finalState = state ?: return@onSession
            dispatcher.onMain { render(finalState) }
        }
    }

    fun sendSpace() {
        if (keyboardState == KeyboardState.English) {
            afterPendingCommits {
                proxy.insertText(" ")
                refreshEnglishSuggestions()
            }
            return
        }
        // Khmer is written without spaces between words: Space while a word is typed commits it
        // and adds nothing; Space with nothing typed types a real space.
        if (keyboardState == KeyboardState.SuggestCharacter) {
            // Nothing composes here; the space goes straight in.
            afterPendingCommits { proxy.insertText(" ") }
        } else if (romanBuffer.isNotEmpty()) {
            commitComposition()
        } else {
            commitComposition(suffix = " ")
        }
    }

    fun sendReturn() {
        if (keyboardState == KeyboardState.English) {
            // Passthrough mode still honors the field's Editor Action, so Enter
            // searches/sends rather than dropping a newline (which a single-line
            // field renders as a space — the Google Search bug).
            afterPendingCommits {
                performEnterTerminal()
                refreshEnglishSuggestions()
            }
            return
        }
        if (keyboardState == KeyboardState.SuggestCharacter) {
            selectCandidate(0)
            return
        }
        if (romanBuffer.isNotEmpty()) {
            // Two-step: Enter while composing only COMMITS the Khmer (the confirm
            // step). The field's action / newline happens on the next Enter, once
            // the buffer is empty — so a search isn't fired on an unconfirmed word.
            commitComposition()
            return
        }
        afterPendingCommits { performEnterTerminal() }
    }

    // Enter with nothing left to commit: perform the field's Editor Action, or
    // insert a newline when the field has none / is multiline.
    private fun performEnterTerminal() {
        when (val behavior = enterBehavior) {
            is EnterBehavior.PerformAction -> proxy.performEditorAction(behavior.actionId)
            EnterBehavior.SendEnterKey -> proxy.sendEnterKey()
            EnterBehavior.Newline -> proxy.insertText("\n")
        }
    }

    fun toggleSuggestCharacter() {
        when (keyboardState) {
            KeyboardState.Panel -> transitionTo(KeyboardState.Qwerty)
            KeyboardState.SuggestCharacter -> {
                dispatcher.onSession { session.exitCharPick() }
                lastState = null
                transitionTo(KeyboardState.Qwerty)
            }
            KeyboardState.Qwerty,
            KeyboardState.English -> {
                deleteRomanInField()
                romanBuffer = ""
                romanCursor = null
                dispatcher.onSession { session.enterCharPick() }
                lastState = null
                transitionTo(KeyboardState.SuggestCharacter)
                onSuggestCharacterReset?.invoke()
            }
        }
    }

    fun togglePanel() = toggleSuggestCharacter()

    fun focusSegment(index: Int) {
        val current = lastState ?: return
        val segments = current.segments
        if (segments.isEmpty()) {
            // Single word: the preedit word is tappable and commits the shown
            // (selected) candidate directly — mirrors iOS chipTapped (ADR-0012).
            commitComposition()
            return
        }
        if (index < 0 || index >= segments.size) return
        val focusedIndex = current.focusedSegmentIndex ?: 0
        if (index == focusedIndex && !current.segmentEditActive) {
            // Second tap on the already-focused segment: enter Segment Edit Mode.
            render(session.processTab())
            transitionTo(KeyboardState.Qwerty)
        } else if (index != focusedIndex) {
            // First tap on a different segment: focus it only (highlight), no
            // edit mode. A follow-up tap on it then edits. Uses the focus-only
            // session primitive since arrows are inert outside edit mode.
            render(session.focusSegment(index))
        }
    }

    // English mode only: the ✦ slot is Shift there. `nowMs` tells a double tap
    // (caps lock) from two separate taps.
    fun tapShift(nowMs: Long) {
        if (keyboardState != KeyboardState.English) return
        updateShift { shift.tap(nowMs) }
    }

    // Tapping an English suggestion: replace the word being typed with it, then a space.
    fun selectEnglishSuggestion(word: String) {
        if (keyboardState != KeyboardState.English) return
        afterPendingCommits {
            val typed = EnglishSuggest.currentWord(proxy.textBeforeCursor ?: "")
            if (typed.isNotEmpty()) proxy.deleteBackward(typed.length)
            proxy.insertText("$word ")
            refreshEnglishSuggestions()
        }
    }

    // English mode with a word before the cursor: the row shows suggestions, else the tool pill.
    val isTypingEnglishWord: Boolean
        get() = keyboardState == KeyboardState.English &&
            EnglishSuggest.currentWord(proxy.textBeforeCursor ?: "").isNotEmpty()

    fun toggleEnglish() {
        when (keyboardState) {
            KeyboardState.English -> transitionTo(KeyboardState.Qwerty)
            else -> {
                dispatcher.onSession {
                    session.exitCharPick()
                    session.processEnter()
                }
                // The roman stays in the field as literal text, with the caret after it.
                moveCaretToRomanEnd()
                if (commitsInFlight > 0 && romanBuffer.isNotEmpty()) leftAsText.addLast(commitsIssued to romanBuffer)
                romanBuffer = ""
                lastState = null
                transitionTo(KeyboardState.English)
            }
        }
    }

    fun selectCandidate(index: Int) {
        if (keyboardState == KeyboardState.SuggestCharacter) {
            lastState?.candidates?.getOrNull(index)?.let { proxy.insertText(it) }
            dispatcher.onSession { session.enterCharPick() }
            lastState = null
            onSuggestCharacterReset?.invoke()
            transitionTo(KeyboardState.SuggestCharacter)
            return
        }
        render(session.processDigit(index + 1))
    }

    // Tapping a Phrase Wheel card selects that whole-phrase reading (ADR-0015): it
    // becomes the strip's preview; Space/Enter then commit it. Tapping never commits.
    fun selectPhrase(index: Int) {
        render(session.selectPhrase(index))
    }

    // Holding a Phrase Wheel card commits that reading in one step: select, then commit.
    fun commitPhrase(index: Int) {
        if (romanBuffer.isEmpty()) return
        commitComposition(phraseIndex = index)
    }

    // ── Roman cursor ──────────────────────────────────────────────────────────

    // One step of the space-bar slide (-1 left, +1 right). While composing it moves the cursor
    // inside the roman; with nothing composed (English Mode included) it moves the app's caret
    // one Khmer cluster. Returns whether it moved: false at an end, in Segment Edit Mode, in
    // the Panel and Suggest Character states, and while a commit is still on its way.
    fun moveCursor(direction: Int): Boolean {
        if (keyboardState != KeyboardState.Qwerty && keyboardState != KeyboardState.English) return false
        // The app's caret must stay where a commit still on its way puts its Khmer.
        if (commitsInFlight > 0) return false
        return if (romanBuffer.isEmpty()) moveAppCaret(direction) else moveRomanCursor(direction)
    }

    private fun moveRomanCursor(direction: Int): Boolean {
        if (lastState?.segmentEditActive == true) return false
        // Same clamp rule as the session; null stands for the end.
        val from = romanCursor ?: romanBuffer.length
        val to = (from + direction).coerceIn(0, romanBuffer.length)
        if (to == from) return false
        romanCursor = if (to >= romanBuffer.length) null else to
        // Roman letters are one UTF-16 unit each, so the app's caret moves one unit with it.
        proxy.moveCaret(direction)
        // A move changes no candidates, so the session's reply is not rendered.
        dispatcher.onSession { session.moveRomanCursor(direction) }
        if (decodePending) onPendingDecode?.invoke(romanBuffer) else rerender()
        return true
    }

    private fun moveAppCaret(direction: Int): Boolean {
        val step = if (direction < 0) {
            KhmerCaretStep.left(proxy.textBeforeCursor ?: "")
        } else {
            KhmerCaretStep.right(proxy.textAfterCursor ?: "")
        }
        if (step == 0) return false
        proxy.moveCaretOneCluster(if (direction < 0) -step else step)
        refreshEnglishSuggestions()
        return true
    }

    // ── Personal words ────────────────────────────────────────────────────────

    // Replace the saved personal words (the words file body). While composing, the strip and
    // the candidate row redraw so a saved word moves first at once.
    fun setPersonalWords(tsv: String) {
        dispatcher.onSession {
            val state = session.setPersonalWords(tsv)
            dispatcher.onMain { if (romanBuffer.isNotEmpty()) render(state) }
        }
    }

    // The word ✎ opens the spelling screen on: the segment the person tapped (highlighted, or open
    // in Segment Edit Mode), else the whole composition; null when nothing is composing (also when the composition went away
    // before the answer arrived). A decode still waiting after fast typing runs first, so the
    // prefilled guess matches the roman.
    fun spellTarget(onReady: (SpellTarget?) -> Unit) {
        modelRefiner.cancel()
        val decode = decodePending
        recomputer.cancel()
        decodePending = false
        dispatcher.onSession {
            val refreshed = if (decode) session.recomputeNow() else null
            val target = session.spellTarget()
            dispatcher.onMain {
                if (refreshed != null) render(refreshed)
                // The field may have been cleared while the target was on its way.
                onReady(if (romanBuffer.isEmpty()) null else target)
            }
        }
    }

    // Save: the session takes the new words file body, then applies the spelled word. A
    // whole-composition target replaces the roman in the field with `khmer`; a segment target
    // puts `khmer` in that segment and the phrase keeps composing.
    fun finishSpell(target: SpellTarget, khmer: String, personalWordsTsv: String) {
        modelRefiner.cancel()
        recomputer.cancel()
        decodePending = false
        dispatcher.onSession {
            session.setPersonalWords(personalWordsTsv)
            val state = session.finishSpell(target, khmer)
            dispatcher.onMain {
                val committed = state.commitText
                if (!committed.isNullOrEmpty()) {
                    deleteRomanInField()
                    proxy.insertText(committed)
                    romanBuffer = ""
                    romanCursor = null
                }
                render(state)
            }
        }
    }

    // ── Next-word row ─────────────────────────────────────────────────────────

    // Recomputes the row from the text before the caret (focus, a moved caret, an edit outside
    // the keyboard) and emits it. The text is read once the commits on their way have landed.
    fun refreshNextWordRow() {
        afterPendingCommits {
            val text = proxy.textBeforeCursor ?: ""
            dispatcher.onSession {
                val row = session.nextWordRowForText(text)
                dispatcher.onMain { emitNextWordRow(row) }
            }
        }
    }

    // The person tapped `word` in the row. A space the keyboard typed after the last word goes
    // first, so the words join; the session learns the word and the row after it is emitted.
    // Runs on the session queue behind every keystroke and lands in the field like a commit.
    fun acceptPrediction(word: String) {
        if (romanBuffer.isNotEmpty()) return
        commitsInFlight++
        val commit = ++commitsIssued
        dispatcher.onSession {
            var row: NextWordRow? = null
            try {
                row = session.acceptPrediction(word)
            } finally {
                val landed = row
                dispatcher.onMain { landPrediction(commit, word, landed) }
            }
        }
    }

    // The Forget card on a learned word in the row: removes the learned pair from the current
    // context to `word` and emits the row without it. Then `done` gets, on main, Undo (it puts the
    // pair back and emits the row again), or null when nothing was learned there. Both run on the
    // session queue, so Undo always follows the forget.
    fun forgetLearned(word: String, done: (undo: (() -> Unit)?) -> Unit) {
        dispatcher.onSession {
            val forgotten = session.forgetLearned(word)
            val row = session.nextWordRow()
            dispatcher.onMain {
                emitNextWordRow(row)
                done(forgotten?.let { pair -> { restoreLearned(pair) } })
            }
        }
    }

    private fun restoreLearned(pair: ForgottenPair) {
        dispatcher.onSession {
            session.restoreLearned(pair)
            val row = session.nextWordRow()
            dispatcher.onMain { emitNextWordRow(row) }
        }
    }

    // Off for fields that must not teach the keyboard (see LearningPolicy).
    fun setLearningEnabled(enabled: Boolean) {
        dispatcher.onSession { session.setLearningEnabled(enabled) }
    }

    // Commits the word being typed, if any, then runs `then` once every commit on its way has
    // landed (the emoji search leaves its buffer only after the query's last word is in it).
    fun commitThen(then: () -> Unit) {
        if (romanBuffer.isNotEmpty()) commitComposition()
        afterPendingCommits(then)
    }

    // Draw the last state again (spell mode closed without a change).
    fun rerender() {
        onRender?.invoke(lastState ?: KhmerRenderState())
    }

    // ── Private ───────────────────────────────────────────────────────────────

    // The roman leaves the field at once; the commit runs on the session queue behind every
    // keystroke still there, and the Khmer (then `suffix`) goes in when it lands. Mirrors iOS
    // commitComposition.
    private fun commitComposition(suffix: String? = null, phraseIndex: Int? = null) {
        if (keyboardState == KeyboardState.SuggestCharacter) return
        modelRefiner.cancel()
        recomputer.cancel()
        // A keystroke whose decode has not run yet left the session's words behind the roman;
        // decode first so the commit matches what was typed.
        val decode = decodePending
        decodePending = false
        deleteRomanInField()
        romanBuffer = ""
        romanCursor = null
        // The old composition's state must not steer keys typed before the commit lands.
        lastState = null
        commitsInFlight++
        val commit = ++commitsIssued
        dispatcher.onSession {
            var state: KhmerRenderState? = null
            var row: NextWordRow? = null
            try {
                if (decode) session.recomputeNow()
                if (phraseIndex != null) session.selectPhrase(phraseIndex)
                state = session.processEnter()
                row = session.nextWordRow()
            } finally {
                // A commit that fails still leaves the queue, so later edits stop waiting for it.
                val landed = state
                val landedRow = row
                dispatcher.onMain { landCommit(commit, landed, suffix, landedRow) }
            }
        }
    }

    // Commit number `commit` lands: its Khmer (then `suffix`) goes into the field, then the
    // next-word row after it is emitted; `state` is null when the commit failed. Commits land in
    // the order they were issued.
    private fun landCommit(commit: Int, state: KhmerRenderState?, suffix: String?, row: NextWordRow?) {
        commitsInFlight--
        if (state != null) {
            val khmer = if (state.segments.isEmpty()) {
                state.commitText ?: ""
            } else {
                state.segments.joinToString(separator = "") { it.output }
            }
            // Text typed since the commit went into the field first; the Khmer belongs before it.
            val typedSince = leftAsText.joinToString("") { it.second } + romanBuffer
            if (typedSince.isNotEmpty()) proxy.deleteBackward(typedSince.length)
            if (khmer.isNotEmpty()) proxy.insertText(khmer)
            if (suffix != null) proxy.insertText(suffix)
            if (typedSince.isNotEmpty()) proxy.insertText(typedSince)
            // A new composition keeps its own strip.
            if (romanBuffer.isEmpty()) render(state)
            if (keyboardState == KeyboardState.Panel) transitionTo(KeyboardState.Qwerty)
        }
        // Text left after this commit's place has no commit before it to wait for any more.
        leftAsText.removeAll { it.first <= commit }
        if (row != null) emitNextWordRow(row)
    }

    // Accepted prediction number `commit` lands: `word` goes in before the text typed since; `row`
    // is null when the session failed.
    private fun landPrediction(commit: Int, word: String, row: NextWordRow?) {
        commitsInFlight--
        val typedSince = leftAsText.joinToString("") { it.second } + romanBuffer
        if (typedSince.isNotEmpty()) proxy.deleteBackward(typedSince.length)
        proxy.insertText(word)
        if (typedSince.isNotEmpty()) proxy.insertText(typedSince)
        leftAsText.removeAll { it.first <= commit }
        if (row != null) emitNextWordRow(row)
    }

    // The row belongs to the idle keyboard; a composition started since keeps its own strip.
    private fun emitNextWordRow(row: NextWordRow) {
        if (romanBuffer.isEmpty()) onNextWordRow?.invoke(row)
    }

    // Runs a field edit outside the roman after every commit still on its way, so the field
    // keeps keystroke order.
    private fun afterPendingCommits(edit: () -> Unit) {
        if (commitsInFlight == 0) {
            edit()
        } else {
            dispatcher.onSession { dispatcher.onMain(edit) }
        }
    }

    private fun refreshEnglishSuggestions() {
        val callback = onEnglishSuggestions ?: return
        if (keyboardState != KeyboardState.English) return
        val word = EnglishSuggest.currentWord(proxy.textBeforeCursor ?: "")
        callback(if (word.isEmpty()) emptyList() else englishCompletions(word))
    }

    private fun updateShift(change: () -> Unit) {
        val before = shift.state
        change()
        if (shift.state != before) onShiftChange?.invoke(shift.state)
    }

    private fun render(state: KhmerRenderState) {
        lastState = state
        if (state.segmentEditActive) {
            moveCaretToRomanEnd()
            showRomanInField(state.segments.joinToString("") { it.input })
        }
        onRender?.invoke(state)
    }

    // Replace the roman in the field with `roman`, the app's caret at its end. Segment Edit Mode
    // changes the middle of the composition, which the per-key appends and deletes cannot
    // express; only the tail after the first difference is rewritten.
    private fun showRomanInField(roman: String) {
        val edit = romanFieldDiff(romanBuffer, roman)
        if (edit.deleteCount > 0) proxy.deleteBackward(edit.deleteCount)
        if (edit.insert.isNotEmpty()) proxy.insertText(edit.insert)
        romanBuffer = roman
    }

    // Remove the roman letter before the cursor (the app's caret sits there) and step the cursor
    // back. False at the start of the roman, where nothing is deleted.
    private fun deleteBeforeCursor(): Boolean {
        val cursor = romanCursor ?: return false
        if (cursor == 0) return false
        proxy.deleteBackward()
        romanBuffer = romanBuffer.removeRange(cursor - 1, cursor)
        romanCursor = cursor - 1
        return true
    }

    // Remove the whole roman from the field: the letters before the app's caret and after it.
    private fun deleteRomanInField() {
        if (romanBuffer.isEmpty()) return
        val cursor = romanCursor ?: romanBuffer.length
        proxy.deleteAround(cursor, romanBuffer.length - cursor)
    }

    // Put the app's caret at the end of the roman and the cursor with it.
    private fun moveCaretToRomanEnd() {
        val cursor = romanCursor ?: return
        proxy.moveCaret(romanBuffer.length - cursor)
        romanCursor = null
    }

    private fun transitionTo(state: KeyboardState) {
        if (keyboardState == state) return
        // Shift belongs to English mode; leaving it drops Shift silently (the
        // transition redraws the whole layout anyway).
        val leavingEnglish = keyboardState == KeyboardState.English
        if (leavingEnglish) shift.reset()
        keyboardState = state
        // The next field starts from this; ✦ and Khmer both mean English is off.
        if (leavingEnglish || state == KeyboardState.English) languageMode.isEnglish = state == KeyboardState.English
        onTransition?.invoke(state)
        if (leavingEnglish) onEnglishSuggestions?.invoke(emptyList())
        if (state == KeyboardState.English) refreshEnglishSuggestions()
    }

    // Mirrors Rust `is_single_keycap_char`: an ASCII graphic that is not a letter — digits,
    // punctuation, symbols. These auto-commit to a Khmer form rather than composing. Keep this in
    // sync with the Rust rule; if it widens/narrows there, update it here too.
    private fun isSingleKeycap(ch: String): Boolean =
        ch.length == 1 && ch[0].code in 0x21..0x7E && !ch[0].isLetter()
}
