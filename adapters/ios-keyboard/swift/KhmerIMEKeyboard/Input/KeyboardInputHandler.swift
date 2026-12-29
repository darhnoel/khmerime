import Foundation

protocol ModelRefineTask: AnyObject {
    func cancel()
}

protocol ModelRefineScheduler {
    func schedule(after delay: TimeInterval, block: @escaping () -> Void) -> ModelRefineTask
}

final class DispatchModelRefineScheduler: ModelRefineScheduler {
    func schedule(after delay: TimeInterval, block: @escaping () -> Void) -> ModelRefineTask {
        let task = DispatchModelRefineTask(block: block)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task.workItem)
        return task
    }
}

private final class DispatchModelRefineTask: ModelRefineTask {
    let workItem: DispatchWorkItem

    init(block: @escaping () -> Void) {
        workItem = DispatchWorkItem(block: block)
    }

    func cancel() { workItem.cancel() }
}

// KeyboardInputHandler
// ====================
// Pure-Swift input logic extracted from KeyboardViewController so it can be
// unit-tested without a running UIInputViewController / textDocumentProxy.
//
// The handler owns:
//   • romanBuffer     — speculative roman chars currently in the host text field
//   • keyboardState   — current layer (qwerty / numeric / symbols / panel / charPick)
//   • lastState       — most recent IosRenderState from the session
//   • dispatcher      — controls where session calls execute (background queue in
//                       production, inline in tests). See KeyboardDispatcher.swift.
//
// Dispatch contract
// -----------------
// For letter keys (sendChar): proxy.insertText is immediate on the calling thread.
// The session call and render are deferred through the dispatcher. Letters never
// produce commitText, so no proxy mutation happens in the deferred block.
//
// For commit-path operations (space / return / commitComposition): roman chars are
// deleted immediately (count is known from romanBuffer). The Khmer commit text is
// inserted inside the onMain block, after the session has resolved it. This
// preserves correct ordering even when those operations are deferred.
//
// UI callbacks (set by KeyboardViewController in viewDidLoad):
//   onTransition      — called when keyboardState changes; VC updates view visibility
//   onRender          — called with a new state and the roman-hint string the strip
//                       should display in its top row
//   onStripClear      — called when the strip should be blanked
//
// Android equivalent
// ------------------
// Extract the same logic from InputMethodService into a plain Kotlin class:
//
//   class KeyboardInputHandler(
//       private val proxy: TextProxy,
//       private val session: KeyboardSession,
//   ) {
//       var onTransition: ((KeyboardState) -> Unit)? = null
//       // … same pattern
//   }

// SpellMode
// =========
// The personal word being spelled: what ✎ opened on (the whole composition, or the segment in
// Segment Edit Mode), the Rust spelling editor, its latest snapshot, and a notice line for the
// strip (the Full Access message after a Save that could not be stored).
final class SpellMode {
    let target: IosSpellTarget
    let editor: KhmerSpellEditor
    fileprivate(set) var snapshot: IosSpellSnapshot
    fileprivate(set) var notice: String?

    init(target: IosSpellTarget) {
        self.target = target
        editor = KhmerSpellEditor(initial: target.initial)
        snapshot = editor.snapshot()
    }
}

final class KeyboardInputHandler {

    let proxy: TextProxy
    let session: KeyboardSession
    private let dispatcher: KeyboardDispatcher
    private let modelRefineScheduler: ModelRefineScheduler
    // Shared by every handler in the process, so English stays on from one field to the next.
    private let languageMode: LanguageMode

    // MARK: - State

    private(set) var keyboardState: KeyboardState = .qwerty
    private(set) var isEnglishMode = false {
        // Shift belongs to English mode; leaving it drops Shift silently
        // (onEnglishModeChanged redraws the keycaps anyway).
        didSet {
            guard oldValue != isEnglishMode else { return }
            languageMode.isEnglish = isEnglishMode
            if isEnglishMode {
                englishWord = Self.currentEnglishWord(proxy.documentContextBeforeInput ?? "")
                refreshEnglishSuggestions()
            } else {
                shift.reset()
                englishWord = ""
                onEnglishSuggestions?([])
            }
        }
    }
    private let shift = ShiftLatch()
    var shiftState: ShiftState { shift.state }
    private var romanBuffer = "" {
        didSet { if romanBuffer.isEmpty { fieldPlan = [] } }
    }
    // Char index of the roman cursor inside `romanBuffer`; nil = at the end (the usual case).
    // Tracked here and never synced from render state: a render can lag a key that is already in
    // the field. The app's caret sits at the cursor, so a mid-roman letter or ⌫ is the plain
    // field edit there.
    private(set) var romanCursor: Int?
    // The field states (roman, cursor) the keyboard's own edits and caret moves have sent since
    // the context last confirmed one, oldest first, ending at the current state. The context
    // lags them, so the external-change check in textDidChange() accepts any of them.
    private var fieldPlan: [(roman: String, cursor: Int)] = []
    // Commits whose Khmer has not reached the field yet; the slide waits for them.
    private var commitsInFlight = 0
    // Nothing of the keyboard's own is in the field or on its way there.
    var isSettled: Bool { romanBuffer.isEmpty && commitsInFlight == 0 }
    // Slide steps over the app's text caret. The proxy's context lags the caret, so each step
    // records the UTF-16 caret position it expects (`caretPlan`); `caretShown` is the position
    // the context last showed and `caretTextLength` the text length it showed it for.
    private var caretShown = 0
    private var caretPlan: [Int] = []
    private var caretTextLength = -1
    private(set) var lastState: IosRenderState?

    // Counts how many roman-buffer chars were deleted by backspaceHoldFired()
    // without a matching session call. backspaceHoldEnded() drains this with
    // one batched session block, then resets to 0.
    private var pendingHoldBackspaces = 0

    // Incremented on every forward or reverse Composition edit. An asynchronous
    // render is only applied if its captured revision still matches, so neither
    // typing nor Backspace can restore a result produced for older input.
    private var compositionRevision = 0
    // Debounced model refinement. Fires refineWithModel() on a pause (off the keystroke hot
    // path); the model lazy-loads on the first fire.
    private var refineTask: ModelRefineTask?

    // Set after deleteBackward×N + insertText(Khmer). iOS silently appends a
    // trailing space (autocorrect replacement detection) but documentContextBeforeInput
    // is stale until UIKit calls textDidChange(), so the check must live there.
    private var pendingAutoSpaceCheck = false

    // Spell mode (personal words). `spelling` is non-nil exactly while keyboardState == .spell.
    private(set) var spelling: SpellMode?
    private var stateBeforeSpell: KeyboardState = .qwerty
    // Where Save stores the word (the App Group file); nil when the container is unavailable.
    var personalWordsStore: PersonalWordsStore?
    // Writing the shared file needs Full Access; the controller answers from hasFullAccess.
    var hasFullAccess: () -> Bool = { true }
    // Runs the Forget card's saved-words file work off the main thread, in order.
    var personalWordsIO: (@escaping () -> Void) -> Void = { KeyboardInputHandler.personalWordsQueue.async(execute: $0) }
    static let personalWordsQueue = DispatchQueue(label: "com.khmerime.personal-words", qos: .userInitiated)

    // A ✦ tap whose session work has not come back yet. Any other mode or layer tap clears it, so
    // the late answer is ignored.
    private var charPickPending = false
    // The app field's identity: ✦ ends when another field takes the keyboard.
    var currentDocument: () -> AnyHashable? = { nil }
    // The field ✦ was turned on in.
    private var charPickDocument: AnyHashable?

    // MARK: - UI Callbacks

    var onTransition: ((KeyboardState) -> Void)?
    var onRender: ((_ state: IosRenderState, _ romanHint: String) -> Void)?
    var onStripClear: (() -> Void)?
    // Spell mode opened, changed (new snapshot or notice) or closed (nil).
    var onSpellChanged: ((SpellMode?) -> Void)?
    var onEnglishModeChanged: ((Bool) -> Void)?
    // Fired when English-mode Shift turns on/off/locks, so keycaps can redraw.
    var onShiftChanged: ((ShiftState) -> Void)?
    // English mode: completions for the word before the cursor, refreshed after
    // every English edit. Empty = nothing to suggest (or English mode left).
    var onEnglishSuggestions: (([String]) -> Void)?
    // Swappable for tests; defaults to the Rust core's word list.
    var completeEnglish: (String) -> [String] = { englishCompletions(typed: $0, limit: 3) }
    // The next-word row for the idle Khmer keyboard: after each commit and accepted prediction,
    // when the keyboard appears, and when the field changes with nothing composing.
    var onNextWordRow: ((IosNextWordRow) -> Void)?
    // Loads and saves the learned words (the App Group file); nil when the container is unavailable.
    var learnedWords: LearnedWordsSync?
    // Set after a suggestion is inserted as "word ": some apps add their own space
    // after deleteBackward×N + insertText, so textDidChange() trims a double space.
    private var pendingEnglishDoubleSpaceCheck = false
    // The English word being typed, tracked per keystroke: on a device
    // documentContextBeforeInput lags the keyboard's own edits until UIKit calls
    // textDidChange(), which re-reads the field (cursor moves, paste, clear).
    private var englishWord = ""
    /// English Mode with a word being typed: the English row shows its suggestions, not the pill.
    var isTypingEnglishWord: Bool { isEnglishMode && !englishWord.isEmpty }

    // MARK: - Init

    init(
        proxy: TextProxy,
        session: KeyboardSession,
        dispatcher: KeyboardDispatcher = QueuedDispatcher(),
        modelRefineScheduler: ModelRefineScheduler = DispatchModelRefineScheduler(),
        languageMode: LanguageMode = LanguageMode()
    ) {
        self.proxy = proxy
        self.session = session
        self.dispatcher = dispatcher
        self.modelRefineScheduler = modelRefineScheduler
        self.languageMode = languageMode
        isEnglishMode = languageMode.isEnglish
    }

    // MARK: - Lifecycle

    // The learning gate last pushed to the session.
    private(set) var learningAllowed = true

    func focusIn() {
        leaveCharPick()
        // Another keyboard may have changed the language since this one was up.
        let wasEnglish = isEnglishMode
        isEnglishMode = languageMode.isEnglish
        let state = session.focusIn()
        render(state)
        if isEnglishMode {
            englishWord = Self.currentEnglishWord(proxy.documentContextBeforeInput ?? "")
            refreshEnglishSuggestions()
        }
        if isEnglishMode || wasEnglish { onEnglishModeChanged?(isEnglishMode) }
    }

    func focusOut() {
        closeSpelling()
        _ = session.focusOut()
    }

    func textDidChange() {
        applyLearningGate()
        // Focus can move to another field without the keyboard hiding.
        if currentDocument() != charPickDocument { leaveCharPick() }
        if pendingEnglishDoubleSpaceCheck {
            pendingEnglishDoubleSpaceCheck = false
            if (proxy.documentContextBeforeInput ?? "").hasSuffix("  ") {
                proxy.deleteBackward()
            }
        }
        if isEnglishMode {
            englishWord = Self.currentEnglishWord(proxy.documentContextBeforeInput ?? "")
            refreshEnglishSuggestions()
        }

        // Remove the iOS autocorrect auto-space appended after deleteBackward×N +
        // insertText(Khmer). documentContextBeforeInput is now fresh. A commit
        // never inserts "\n" in the same tap (⏎ with preedit commits only), so
        // the auto-space is always the last character when present.
        if pendingAutoSpaceCheck {
            pendingAutoSpaceCheck = false
            if (proxy.documentContextBeforeInput ?? "").hasSuffix(" ") {
                proxy.deleteBackward()
            }
        }

        // With nothing composing, the caret may sit after another word now: the row follows it.
        // A commit still on its way emits its own row when it lands.
        if romanBuffer.isEmpty, commitsInFlight == 0 {
            refreshNextWordRow()
            return
        }

        // Detects external text changes (e.g. ✖ clear in a search bar).
        // If the field no longer shows our roman around its caret, something
        // changed it externally — reset composition and strip.
        guard !romanBuffer.isEmpty, !fieldShowsTheRoman() else { return }
        romanBuffer = ""
        romanCursor = nil
        closeSpelling()
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            _ = self.session.sendReturn()
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                self.onStripClear?()
                if self.keyboardState == .charPick {
                    self.transition(to: .qwerty)
                }
            }
        }
    }

    // MARK: - English Mode Toggle

    func toggleEnglish() {
        if isEnglishMode {
            isEnglishMode = false
        } else {
            leaveCharPick()
            // The roman stays in the field as literal text, with the caret after it.
            moveCaretToRomanEnd()
            dispatcher.onSession { [weak self] in
                guard let self else { return }
                _ = self.session.sendReturn()
                self.dispatcher.onMain { [weak self] in
                    guard let self else { return }
                    self.romanBuffer = ""
                    self.romanCursor = nil
                    self.onStripClear?()
                }
            }
            isEnglishMode = true
        }
        onEnglishModeChanged?(isEnglishMode)
    }

    // English mode only: the ✦ key left of Z is Shift there. `now` tells a
    // double tap (caps lock) from two separate taps.
    func tapShift(now: TimeInterval) {
        guard isEnglishMode else { return }
        updateShift { shift.tap(now: now) }
    }

    // Tapping an English suggestion: replace the word being typed with it, then a space.
    func selectEnglishSuggestion(_ word: String) {
        guard isEnglishMode else { return }
        for _ in englishWord { proxy.deleteBackward() }
        proxy.insertText(word + " ")
        if !englishWord.isEmpty { pendingEnglishDoubleSpaceCheck = true }
        englishWord = ""
        refreshEnglishSuggestions()
    }

    // Letters extend the word, an apostrophe inside a word continues it (don't),
    // anything else (space, punctuation, digits) ends it.
    static func extendEnglishWord(_ word: String, with typed: String) -> String {
        if typed.allSatisfy({ $0.isASCII && $0.isLetter }) { return word + typed }
        if typed == "'" && !word.isEmpty { return word + typed }
        return ""
    }

    // The word being typed: the letters/apostrophes right before the cursor
    // (a leading quote mark is not part of the word).
    static func currentEnglishWord(_ before: String) -> String {
        let tail = before.reversed().prefix { ($0.isASCII && $0.isLetter) || $0 == "'" }
        return String(String(tail.reversed()).drop { $0 == "'" })
    }

    private func refreshEnglishSuggestions() {
        guard let onEnglishSuggestions, isEnglishMode else { return }
        onEnglishSuggestions(englishWord.isEmpty ? [] : completeEnglish(englishWord))
    }

    private func updateShift(_ change: () -> Void) {
        let before = shift.state
        change()
        if shift.state != before { onShiftChanged?(shift.state) }
    }

    // MARK: - Character Input

    // After a typing pause, re-decode with the model (Smart mode only). The model runs
    // off the keystroke hot path and lazy-loads on first fire. Stale fires are dropped via revision.
    private func scheduleModelRefine() {
        refineTask?.cancel()
        let smart = session.isModelMode()
        guard smart else { return }
        let revision = compositionRevision
        // Capture the roman NOW; pass it into the refine so Rust's staleness guard drops the result
        // if a keystroke changes the composition between scheduling and the (async) FFI call.
        let expectedRaw = romanBuffer
        refineTask = modelRefineScheduler.schedule(after: 0.18) { [weak self] in
            guard let self, self.compositionRevision == revision, !self.romanBuffer.isEmpty else { return }
            self.dispatcher.onSession { [weak self] in
                guard let self, self.compositionRevision == revision else { return }
                let state = self.session.refineWithModel(expectedRaw: expectedRaw)
                self.dispatcher.onMain { [weak self] in
                    guard let self, self.compositionRevision == revision else { return }
                    self.render(state)
                }
            }
        }
    }

    func sendChar(_ ch: String) {
        if keyboardState == .charPick {
            dispatcher.onSession { [weak self] in
                guard let self else { return }
                let state = self.session.sendCharacter(ch)
                self.dispatcher.onMain { [weak self] in
                    // ✦ may have ended while the lookup ran.
                    guard let self, self.keyboardState == .charPick else { return }
                    self.render(state)
                }
            }
            return
        }
        if isEnglishMode {
            let typed = shift.apply(ch)
            proxy.insertText(typed)
            englishWord = Self.extendEnglishWord(englishWord, with: typed)
            updateShift { shift.letterTyped() }
            refreshEnglishSuggestions()
            return
        }
        // Proxy insertion is immediate — the typed char appears in the text field
        // before the session block executes (critical for responsiveness).
        if let cursor = romanCursor {
            // Mid-roman: the letter goes in at the app's caret, which sits at the cursor. The
            // session inserts at its own cursor in step.
            proxy.insertText(ch)
            romanBuffer.insert(contentsOf: ch, at: romanBuffer.index(romanBuffer.startIndex, offsetBy: cursor))
            romanCursor = cursor + ch.count
        } else {
            proxy.insertText(ch)
            romanBuffer += ch
        }
        noteFieldState()
        // Optimistic render: show updated roman hint immediately using the last known
        // session state. The deferred render (below) will update candidates once Rust
        // returns. Skip when lastState is nil (first ever keystroke — no stale state
        // to show, and the deferred render fires quickly enough).
        if let currentState = lastState { onRender?(currentState, romanBuffer) }
        compositionRevision += 1
        let myRevision = compositionRevision
        scheduleModelRefine()   // Debounced Smart refinement after the pause.
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.sendCharacter(ch)
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                // Letters never produce commitText; this guard is a safety net
                // for any symbol that might trigger a single-keycap auto-commit.
                if let committed = state.commitText, !committed.isEmpty {
                    self.removeRomanFromField()
                    self.proxy.insertText(committed)
                    self.romanBuffer = ""
                }
                // A newer keystroke has already been dispatched — its render
                // supersedes this one, so skip to avoid a stale UI update.
                guard myRevision == self.compositionRevision else { return }
                self.render(state)
            }
        }
    }

    func sendLiteralKeycap(_ text: String) {
        if isEnglishMode || keyboardState == .charPick || romanBuffer.isEmpty {
            proxy.insertText(text)
            // An apostrophe continues a word (don't); other keycaps end it.
            if isEnglishMode { englishWord = Self.extendEnglishWord(englishWord, with: text) }
            refreshEnglishSuggestions()
            return
        }
        commitComposition(suffix: text)
    }

    func insertQuickAccess(_ text: String) {
        guard romanBuffer.isEmpty else { return }
        proxy.insertText(text)
    }

    // MARK: - Key Actions

    func commitComposition(suffix: String? = nil) {
        commitComposition(suffix: suffix, phraseIndex: nil)
    }

    // Holding wheel Phrase Candidate `index` commits it in one step: select, then commit.
    func commitPhrase(at index: Int) {
        commitComposition(suffix: nil, phraseIndex: index)
    }

    private func commitComposition(suffix: String?, phraseIndex: Int?) {
        guard keyboardState != .charPick else { return }
        // Delete the roman buffer immediately — we know the count now.
        let hadRomanBuffer = !romanBuffer.isEmpty
        removeRomanFromField()
        romanBuffer = ""
        commitsInFlight += 1
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            if let phraseIndex { _ = self.session.selectPhrase(at: phraseIndex) }
            let state = self.session.sendReturn()
            // The session knows the word it just committed; the app's context lags the insert.
            let row = self.session.nextWordRow()
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                self.commitsInFlight -= 1
                let khmerText = state.segments.isEmpty
                    ? (state.commitText ?? "")
                    : state.segments.map { $0.output }.joined()
                if !khmerText.isEmpty {
                    self.proxy.insertText(khmerText)
                    if hadRomanBuffer {
                        // iOS treats deleteBackward×N + insertText as an autocorrect
                        // replacement and appends a trailing space. We can't remove it
                        // synchronously because documentContextBeforeInput is stale here.
                        // textDidChange() is called by UIKit once the insertion is settled
                        // and the context is fresh — the check runs there.
                        self.pendingAutoSpaceCheck = true
                    }
                }
                if let suffix { self.proxy.insertText(suffix) }
                self.onStripClear?()
                self.landNextWordRow(row)
            }
        }
    }

    func spaceTapped() {
        if isEnglishMode {
            proxy.insertText(" ")
            englishWord = ""
            refreshEnglishSuggestions()
            return
        }
        // Khmer is written without spaces between words: Space while a word is typed commits it
        // and adds nothing; Space with nothing typed types a real space.
        // Delete roman immediately, then let session resolve the Khmer commit.
        let hadRomanBuffer = !romanBuffer.isEmpty
        removeRomanFromField()
        romanBuffer = ""
        commitsInFlight += 1
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.sendReturn()
            let row = self.session.nextWordRow()
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                self.commitsInFlight -= 1
                let khmerText = state.segments.isEmpty
                    ? (state.commitText ?? "")
                    : state.segments.map { $0.output }.joined()
                if !khmerText.isEmpty {
                    self.proxy.insertText(khmerText)
                    if hadRomanBuffer { self.pendingAutoSpaceCheck = true }
                }
                if !hadRomanBuffer { self.proxy.insertText(" ") }
                self.onStripClear?()
                self.landNextWordRow(row)
            }
        }
    }

    func returnTapped() {
        if isEnglishMode {
            proxy.insertText("\n")
            englishWord = ""
            refreshEnglishSuggestions()
            return
        }
        if keyboardState == .charPick {
            if let current = lastState, !current.candidates.isEmpty {
                proxy.insertText(current.candidates[0])
                restartCharPick()
            }
            return
        }
        // Standard IME contract (like Japanese/Chinese keyboards):
        //   ⏎ with active preedit  → commit only, no newline (also closes the panel)
        //   ⏎ with no preedit      → newline
        if !romanBuffer.isEmpty {
            commitComposition()
            return
        }
        proxy.insertText("\n")
    }

    func backspaceHoldFired() {
        if isEnglishMode { proxy.deleteBackward(); _ = englishWord.popLast(); refreshEnglishSuggestions(); return }
        if keyboardState == .charPick { proxy.deleteBackward(); return }
        if romanCursor != nil {
            // Mid-roman: the hold stops at the start of the roman.
            if deleteBeforeCursor() {
                pendingHoldBackspaces += 1
                compositionRevision += 1
                refineTask?.cancel()
            }
            return
        }
        if !romanBuffer.isEmpty {
            romanBuffer.removeLast()
            noteFieldState()
            pendingHoldBackspaces += 1
            compositionRevision += 1
            refineTask?.cancel()
        }
        proxy.deleteBackward()
        // No session dispatch — backspaceHoldEnded() batches them all at once.
    }

    func backspaceHoldEnded() {
        let count = pendingHoldBackspaces
        pendingHoldBackspaces = 0
        guard count > 0 else { return }
        let myRevision = compositionRevision
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            var state: IosRenderState?
            for _ in 0..<count { state = self.session.sendBackspace() }
            guard let finalState = state else { return }
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                guard myRevision == self.compositionRevision else { return }
                self.render(finalState)
                if self.romanBuffer.isEmpty {
                    self.onStripClear?()
                } else {
                    self.scheduleModelRefine()
                }
            }
        }
    }

    func backspaceTapped() {
        if isEnglishMode {
            proxy.deleteBackward()
            _ = englishWord.popLast()
            refreshEnglishSuggestions()
            return
        }
        // At the start of the roman there is nothing to delete.
        if keyboardState != .charPick, romanCursor == 0 { return }
        // Backspace changes the same Composition as forward typing. Invalidate any queued
        // forward/model render before it can restore the pre-Backspace candidate state.
        compositionRevision += 1
        refineTask?.cancel()
        if keyboardState == .charPick {
            if let current = lastState, !current.candidates.isEmpty {
                restartCharPick()
            } else {
                proxy.deleteBackward()
            }
            return
        }
        if romanCursor != nil {
            // Mid-roman: delete the letter before the cursor.
            _ = deleteBeforeCursor()
        } else {
            if !romanBuffer.isEmpty { romanBuffer.removeLast() }
            proxy.deleteBackward()
            noteFieldState()
        }
        if romanBuffer.isEmpty {
            onStripClear?()
        } else if let currentState = lastState {
            onRender?(currentState, romanBuffer)
        }
        let myRevision = compositionRevision
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.sendBackspace()
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                guard myRevision == self.compositionRevision else { return }
                self.render(state)
                if self.romanBuffer.isEmpty {
                    self.onStripClear?()
                } else {
                    self.scheduleModelRefine()
                }
            }
        }
    }

    // MARK: - Roman cursor

    // One step of the space-bar slide (-1 left, +1 right). While composing it moves the cursor
    // inside the roman; with nothing composed (also English Mode) it moves the app's text caret
    // one Khmer cluster. Returns whether anything moved: false at an end, in Segment Edit Mode,
    // in the Char Pick and spelling states, and while a commit is still on its way.
    func moveCursor(_ direction: Int) -> Bool {
        guard keyboardState == .qwerty || keyboardState == .numeric || keyboardState == .symbols else { return false }
        // The app's caret must stay where a commit still on its way puts its Khmer.
        guard commitsInFlight == 0 else { return false }
        return romanBuffer.isEmpty ? moveAppCaret(direction) : moveRomanCursor(direction)
    }

    private func moveRomanCursor(_ direction: Int) -> Bool {
        guard lastState?.segmentEditActive != true else { return false }
        // Same clamp rule as the session; nil stands for the end.
        let from = romanCursor ?? romanBuffer.count
        let to = min(max(from + direction, 0), romanBuffer.count)
        guard to != from else { return false }
        romanCursor = to >= romanBuffer.count ? nil : to
        // The app's caret moves with the cursor, over the letter stepped across.
        proxy.adjustTextPosition(byCharacterOffset: direction < 0 ? -romanUTF16(to, from) : romanUTF16(from, to))
        noteFieldState()
        // A move changes no candidates, so the session's reply is not rendered.
        dispatcher.onSession { [weak self] in _ = self?.session.moveRomanCursor(direction) }
        if let currentState = lastState { onRender?(currentState, romanBuffer) }
        return true
    }

    private func moveAppCaret(_ direction: Int) -> Bool {
        let before = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput ?? ""
        let units = Array((before + after).utf16)
        let shown = before.utf16.count

        // The context lags the caret: it can show none, some or all of the steps already sent.
        // Every step records the caret position it expects; the position the context shows says
        // how many of them have landed, and the rest stay pending. Text that changed under the
        // plan (an edit, a paste) starts a fresh one.
        let positions = [caretShown] + caretPlan
        if caretTextLength == units.count, let landed = positions.firstIndex(of: shown) {
            caretPlan.removeFirst(landed)
        } else {
            caretPlan = []
        }
        caretShown = shown
        caretTextLength = units.count

        let caret = caretPlan.last ?? shown
        let step = direction < 0
            ? KhmerCaretStep.left(String(decoding: units[..<caret], as: UTF16.self))
            : KhmerCaretStep.right(String(decoding: units[caret...], as: UTF16.self))
        guard step > 0 else { return false }
        let offset = direction < 0 ? -step : step
        proxy.adjustTextPosition(byCharacterOffset: offset)
        caretPlan.append(caret + offset)
        // The caret left the end of the text, so Return must not strip the user's space.
        if isEnglishMode {
            englishWord = Self.currentEnglishWord(String(decoding: units[..<(caret + offset)], as: UTF16.self))
            refreshEnglishSuggestions()
        }
        return true
    }

    // MARK: - Panel / Layer Switches

    func togglePanel() {
        if isEnglishMode {
            isEnglishMode = false
            onEnglishModeChanged?(false)
        }
        if keyboardState == .charPick {
            transition(to: .qwerty)
            return
        }
        removeRomanFromField()
        romanBuffer = ""
        charPickPending = true
        charPickDocument = currentDocument()
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            _ = self.session.enterCharPick()
            self.dispatcher.onMain { [weak self] in
                guard let self, self.charPickPending else { return }
                self.charPickPending = false
                self.lastState = nil
                self.onStripClear?()
                self.transition(to: .charPick)
            }
        }
    }

    func switchLayer(to state: KeyboardState) {
        transition(to: state)
    }

    // MARK: - Candidate Panel Actions

    // Tapping a segment chip in the strip. A different segment than the one
    // currently focused just moves focus there (so its candidates surface in
    // the persistent candidate row). Re-tapping the already-focused segment
    // is the 2-tap-to-edit gesture: it enters Segment Edit Mode inline via
    // sendTab() — no panel involved either way.
    func chipTapped(at index: Int) {
        guard let current = lastState else { return }
        // A single word has no segments at all (the Rust segmenter only ever
        // populates segments for a real multi-word phrase) — tapping it commits
        // directly, since there's nothing to navigate or edit.
        guard !current.segments.isEmpty else {
            commitComposition()
            return
        }
        let focused = current.focusedSegmentIndex.map { Int($0) } ?? 0
        if index == focused {
            dispatcher.onSession { [weak self] in
                guard let self else { return }
                let state = self.session.sendTab()
                self.dispatcher.onMain { [weak self] in self?.render(state) }
            }
            return
        }
        // Focus-only, like Android's focusSegment. Arrow keys are inert outside Segment Edit
        // Mode, so simulating them here left focus on word 1 and a later word could never be
        // edited by tapping.
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.focusSegment(at: index)
            self.dispatcher.onMain { [weak self] in self?.render(state) }
        }
    }

    // Tapping wheel Phrase Candidate `index` selects it (ADR-0015): make it the active
    // phrase so the strip previews it; Space/Enter then commit it. Tapping never commits.
    func selectPhrase(at index: Int) {
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.selectPhrase(at: index)
            self.dispatcher.onMain { [weak self] in self?.render(state) }
        }
    }

    func selectCandidate(at index: Int) {
        if keyboardState == .charPick {
            if let candidate = lastState?.candidates[safe: index] {
                proxy.insertText(candidate)
            }
            restartCharPick()
            return
        }
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            var state = self.session.selectCandidate(at: index)
            // processDigit leaves Segment Edit Mode active after selecting a candidate.
            // A second sendTab() exits edit mode and pins the segment.
            if state.segmentEditActive { state = self.session.sendTab() }
            self.dispatcher.onMain { [weak self] in self?.render(state) }
        }
    }

    func dismissPanel() {
        transition(to: .qwerty)
    }

    // MARK: - Next-word row

    // The keyboard is about to show: learning follows the field (off in password and code fields),
    // the learned words pick up any change on disk, and the row is computed for the caret. A file
    // that changed (learned openers on a first look, a Settings clear) redraws the row once the
    // session holds it.
    func keyboardWillAppear() {
        applyLearningGate(force: true)
        learnedWords?.load(into: session, dispatcher: dispatcher) { [weak self] in
            self?.refreshNextWordRow()
        }
        refreshNextWordRow()
    }

    // Pushes the field's learning gate to the session. Focus can move to a password-type field
    // (.password, .newPassword, .oneTimeCode) without the keyboard hiding, so textDidChange()
    // re-reads the gate; the session is told only when the answer changes.
    private func applyLearningGate(force: Bool = false) {
        let allowed = proxy.allowsLearning
        guard force || allowed != learningAllowed else { return }
        learningAllowed = allowed
        dispatcher.onSession { [weak self] in self?.session.setLearningEnabled(allowed) }
    }

    // MARK: - Text target (emoji search)

    // The proxy now edits other text (the emoji search field took over, or gave the app back):
    // what was remembered about the old text no longer holds, and learning follows the new one.
    func textTargetChanged() {
        pendingAutoSpaceCheck = false
        pendingEnglishDoubleSpaceCheck = false
        caretPlan = []
        caretTextLength = -1
        applyLearningGate()
        if isEnglishMode {
            englishWord = Self.currentEnglishWord(proxy.documentContextBeforeInput ?? "")
            refreshEnglishSuggestions()
        }
        refreshNextWordRow()
    }

    // Commits the word being typed, if any, to the text the proxy points at now, then runs `done`
    // on main once that commit has landed (the session queue and main run in order).
    func commitPendingComposition(then done: @escaping () -> Void) {
        if !romanBuffer.isEmpty, keyboardState != .charPick { commitComposition() }
        let dispatcher = dispatcher
        dispatcher.onSession { dispatcher.onMain(done) }
    }

    // Recomputes the row from the text before the caret and emits it.
    func refreshNextWordRow() {
        guard isNextWordIdle else { return }
        let text = proxy.documentContextBeforeInput ?? ""
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let row = self.session.nextWordRow(forText: text)
            self.dispatcher.onMain { [weak self] in self?.landNextWordRow(row) }
        }
    }

    // The person tapped `word` in the row: the word goes in, the session learns it, and the row
    // after it is emitted. Ignored while composing or while a commit is on its way.
    func acceptPrediction(_ word: String) {
        guard isNextWordIdle, commitsInFlight == 0 else { return }
        proxy.insertText(word)
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let row = self.session.acceptPrediction(word)
            self.dispatcher.onMain { [weak self] in self?.landNextWordRow(row) }
        }
    }

    // Writes the learned words when they changed (the keyboard is hiding, or a row just landed).
    func saveLearnedWords() {
        learnedWords?.save(from: session, dispatcher: dispatcher)
    }

    // The row belongs to the idle Khmer keyboard.
    private var isNextWordIdle: Bool {
        romanBuffer.isEmpty && !isEnglishMode && keyboardState != .charPick && spelling == nil
    }

    // Emits `row` while the keyboard is still idle (a composition started since keeps its own
    // strip), then saves what the commit or accepted word taught the session.
    private func landNextWordRow(_ row: IosNextWordRow) {
        if isNextWordIdle { onNextWordRow?(row) }
        saveLearnedWords()
    }

    // MARK: - Forget card

    // Forgets the learned pair from the row's context to `word`, emits the row, and hands `done`
    // (on main) the pair for Undo; nil when nothing was learned there.
    func forgetLearned(_ word: String, done: @escaping (IosForgottenPair?) -> Void) {
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let pair = self.session.forgetLearned(word)
            let row = self.session.nextWordRow()
            self.dispatcher.onMain { [weak self] in
                self?.landNextWordRow(row)
                done(pair)
            }
        }
    }

    // Undo for forgetLearned: puts the pair back and emits the row.
    func restoreLearned(_ pair: IosForgottenPair) {
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            self.session.restoreLearned(pair)
            let row = self.session.nextWordRow()
            self.dispatcher.onMain { [weak self] in self?.landNextWordRow(row) }
        }
    }

    // Forgets the saved word behind a ★ chip: the file drops it off the main thread, the session
    // takes the new list (the ★ goes), and `done` (on main) gets what was removed. Nil when there
    // is no Full Access, no file, nothing to remove, or the write failed.
    func forgetSaved(_ word: PersonalWord, done: @escaping (PersonalWordsRemoval?) -> Void) {
        guard hasFullAccess(), let store = personalWordsStore else {
            done(nil)
            return
        }
        personalWordsIO { [weak self] in
            let removal = try? store.forget(roman: word.roman, khmer: word.khmer)
            self?.dispatcher.onMain { [weak self] in
                guard let self, let removal, !removal.removed.isEmpty else {
                    done(nil)
                    return
                }
                self.setPersonalWords(removal.words)
                done(removal)
            }
        }
    }

    // Undo for forgetSaved: the words go back where they stood and the session takes the list.
    // A failed write leaves the word forgotten.
    func restoreSaved(_ removal: PersonalWordsRemoval) {
        guard let store = personalWordsStore else { return }
        personalWordsIO { [weak self] in
            guard let words = try? store.restore(removal) else { return }
            self?.dispatcher.onMain { [weak self] in self?.setPersonalWords(words) }
        }
    }

    // MARK: - Personal words

    // Replaces the saved personal words (oldest first). While composing, the strip and the
    // candidate row redraw so a saved word moves first at once.
    func setPersonalWords(_ words: [PersonalWord]) {
        let words = words.map { IosPersonalWord(roman: $0.roman, khmer: $0.khmer) }
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let state = self.session.setPersonalWords(words)
            self.dispatcher.onMain { [weak self] in
                guard let self, !self.romanBuffer.isEmpty, self.spelling == nil else { return }
                self.render(state)
            }
        }
    }

    // ✎: spell the guess for the segment the person tapped (highlighted, or open in Segment Edit
    // Mode), else for the whole composition.
    // Nothing opens when the composition went away (or changed) before the target arrived.
    func openSpellMode() {
        guard spelling == nil, !isEnglishMode, keyboardState != .charPick, !romanBuffer.isEmpty else { return }
        refineTask?.cancel()
        let revision = compositionRevision
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            let target = self.session.spellTarget()
            self.dispatcher.onMain { [weak self] in
                guard let self, let target, self.spelling == nil,
                      revision == self.compositionRevision, !self.romanBuffer.isEmpty else { return }
                let spell = SpellMode(target: target)
                self.spelling = spell
                self.stateBeforeSpell = self.keyboardState
                self.transition(to: .spell)
                self.onSpellChanged?(spell)
            }
        }
    }

    // One edit on the spelling editor (a key, a tab, the cursor, a syllable). Clears the notice.
    func editSpelling(_ change: (KhmerSpellEditor) -> IosSpellSnapshot) {
        guard let spell = spelling else { return }
        spell.snapshot = change(spell.editor)
        spell.notice = nil
        onSpellChanged?(spell)
    }

    // A part opens the tab its replacement is on; a subscript part also turns the subscript
    // toggle on, so the next consonant replaces it with that consonant's subscript.
    func selectSpellPart(at index: Int) {
        editSpelling { SpellKeyRowSpec.selectPart($0, index: index) }
    }

    // Save: store roman → Khmer, hand the session the new list, apply the word, leave spell mode.
    // When it cannot save, the person stays in spell mode and the strip says why: without Full
    // Access it asks for Full Access; with Full Access on, a failed write says មិនអាចរក្សាទុកបាន.
    func saveSpelling() {
        guard let spell = spelling, spell.snapshot.canSave else { return }
        let khmer = spell.snapshot.text
        guard hasFullAccess(), let store = personalWordsStore else {
            showSpellNotice(SpellCopy.needsFullAccess, on: spell)
            return
        }
        let words: [PersonalWord]
        do {
            words = try store.add(roman: spell.target.roman, khmer: khmer)
        } catch {
            showSpellNotice(SpellCopy.saveFailed, on: spell)
            return
        }
        closeSpelling()
        finishSpell(spell.target, khmer: khmer, words: words)
    }

    // ✕: back to the guess with nothing saved.
    func cancelSpelling() {
        guard spelling != nil else { return }
        closeSpelling()
        if let lastState, !romanBuffer.isEmpty { onRender?(lastState, romanBuffer) }
    }

    private func showSpellNotice(_ notice: String, on spell: SpellMode) {
        spell.notice = notice
        onSpellChanged?(spell)
    }

    private func closeSpelling() {
        guard spelling != nil else { return }
        spelling = nil
        transition(to: stateBeforeSpell == .spell ? .qwerty : stateBeforeSpell)
        onSpellChanged?(nil)
    }

    // The session takes the new list, then applies the spelled word. A whole-composition target
    // replaces the roman in the field with the word; a segment target puts the word in that
    // segment and the phrase keeps composing.
    private func finishSpell(_ target: IosSpellTarget, khmer: String, words: [PersonalWord]) {
        refineTask?.cancel()
        compositionRevision += 1
        let iosWords = words.map { IosPersonalWord(roman: $0.roman, khmer: $0.khmer) }
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            _ = self.session.setPersonalWords(iosWords)
            let state = self.session.finishSpell(target, khmer: khmer)
            self.dispatcher.onMain { [weak self] in
                guard let self else { return }
                if let committed = state.commitText, !committed.isEmpty {
                    let hadRomanBuffer = !self.romanBuffer.isEmpty
                    self.removeRomanFromField()
                    self.proxy.insertText(committed)
                    if hadRomanBuffer { self.pendingAutoSpaceCheck = true }
                    self.romanBuffer = ""
                    self.onStripClear?()
                } else {
                    self.render(state)
                }
            }
        }
    }

    // MARK: - Private

    private func render(_ state: IosRenderState) {
        lastState = state

        // In Segment Edit Mode the field shows just the edit segment's roman, kept in
        // step with the session: entering the mode swaps it in, and the first key
        // replaces the segment's roman rather than appending to it.
        if state.segmentEditActive,
           let editIndex = state.segmentEditIndex.map({ Int($0) }),
           editIndex < state.segments.count {
            moveCaretToRomanEnd()
            showRomanInField(state.segments[editIndex].input)
        }

        onRender?(state, romanBuffer)
    }

    // Replace the roman in the field with `roman`, the app's caret at its end. Segment Edit Mode
    // changes the middle of the composition, which per-key appends and deletes cannot express;
    // only the tail after the first difference is rewritten.
    private func showRomanInField(_ roman: String) {
        let edit = RomanFieldDiff.edit(from: romanBuffer, to: roman)
        for _ in 0..<edit.deleteCount { proxy.deleteBackward() }
        if !edit.insert.isEmpty { proxy.insertText(edit.insert) }
        romanBuffer = roman
        noteFieldState()
    }

    // Remove the roman letter before the cursor (the app's caret sits there) and step the cursor
    // back. False at the start of the roman, where nothing is deleted.
    private func deleteBeforeCursor() -> Bool {
        guard let cursor = romanCursor, cursor > 0 else { return false }
        proxy.deleteBackward()
        romanBuffer.remove(at: romanBuffer.index(romanBuffer.startIndex, offsetBy: cursor - 1))
        romanCursor = cursor - 1
        noteFieldState()
        return true
    }

    // Remove the whole roman from the field. iOS has no forward delete, so the caret first moves
    // to the end of the roman; the app applies the keyboard's edits in order.
    private func removeRomanFromField() {
        moveCaretToRomanEnd()
        for _ in romanBuffer { proxy.deleteBackward() }
    }

    // Put the app's caret at the end of the roman and the cursor with it.
    private func moveCaretToRomanEnd() {
        guard let cursor = romanCursor else { return }
        proxy.adjustTextPosition(byCharacterOffset: romanUTF16(cursor, romanBuffer.count))
        romanCursor = nil
        noteFieldState()
    }

    // The UTF-16 length of the roman's chars `from..<to`, the unit adjustTextPosition counts.
    private func romanUTF16(_ from: Int, _ to: Int) -> Int {
        let start = romanBuffer.index(romanBuffer.startIndex, offsetBy: from)
        return romanBuffer[start..<romanBuffer.index(start, offsetBy: to - from)].utf16.count
    }

    // Record the field state the keyboard just sent: the roman and where the app's caret sits in
    // it. Kept short; the context catches up within a few edits.
    private func noteFieldState() {
        guard !romanBuffer.isEmpty else { return }
        let state = (roman: romanBuffer, cursor: romanCursor ?? romanBuffer.count)
        if let last = fieldPlan.last, last == state { return }
        fieldPlan.append(state)
        if fieldPlan.count > Self.fieldPlanLimit { fieldPlan.removeFirst() }
    }

    private static let fieldPlanLimit = 32

    // Whether the field still shows the roman around the app's caret: the roman before the cursor
    // ends the text before the caret and the rest starts the text after it (a field that reports
    // nothing after the caret gets the first check only). The context lags the keyboard's own
    // edits and caret moves, so any state they sent counts; the states before it have landed.
    private func fieldShowsTheRoman() -> Bool {
        noteFieldState()
        let before = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput
        let shown = fieldPlan.firstIndex { state in
            let split = state.roman.index(state.roman.startIndex, offsetBy: state.cursor)
            let rest = state.roman[split...]
            guard before.hasSuffix(state.roman[..<split]) else { return false }
            // At the end of the roman the text after the caret is not read, as before the slide.
            guard !rest.isEmpty, let after else { return true }
            return after.hasPrefix(rest)
        }
        guard let shown else { return false }
        fieldPlan.removeFirst(shown)
        return true
    }

    private func transition(to newState: KeyboardState) {
        if newState != .charPick { endCharPickSession() }
        keyboardState = newState
        onTransition?(newState)
    }

    // ✦ off, on screen and in the session; also a ✦ tap still on its way.
    private func leaveCharPick() {
        if keyboardState == .charPick {
            transition(to: .qwerty)
        } else {
            endCharPickSession()
        }
    }

    // The session half of leaving ✦, behind the lookups already on the session queue.
    private func endCharPickSession() {
        guard keyboardState == .charPick || charPickPending else { return }
        charPickPending = false
        dispatcher.onSession { [weak self] in _ = self?.session.exitCharPick() }
        lastState = nil
        onStripClear?()
    }

    // ✦ stays on with an empty lookup, ready for the next letter.
    private func restartCharPick() {
        dispatcher.onSession { [weak self] in
            guard let self else { return }
            _ = self.session.enterCharPick()
            self.dispatcher.onMain { [weak self] in
                // ✦ may have ended while the reset ran.
                guard let self, self.keyboardState == .charPick else { return }
                self.lastState = nil
                self.onStripClear?()
            }
        }
    }
}

// MARK: - Array safe subscript

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
