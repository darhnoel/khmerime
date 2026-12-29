import UIKit
import os

// KeyboardViewController
// ======================
// Thin UIKit shell. All input logic lives in KeyboardInputHandler.
// This class only: builds views, wires buttons → handler, and translates
// handler callbacks into UIKit view updates.
//
// Android equivalent
// ------------------
// Maps to an Android InputMethodService subclass whose onKey* methods
// delegate directly to KeyboardInputHandler.
//
// Keyboard states
// ---------------
//   .qwerty    Default roman-input view. ✦ in shift slot (⇧ in English mode),
//              globe/123/space/EN/⏎ bottom.
//   .numeric   123 layer: 1–0, punctuation, #+=, ABC/space/⏎.
//   .symbols   #+= layer: []{}#%^*+=, currencies, 123/space/⏎.
//   .charPick  CharPick mode: qwerty stays visible, ✦ highlighted, letter keys
//              browse Khmer characters without inserting roman text.
//
// The emoji panel (☺) lays over these states; EmojiFlow owns its states (see EmojiFlow.swift).

class KeyboardViewController: UIInputViewController {

    // MARK: - Temporary Diagnostics

    private static var nextDebugID = 0
    private static var activeDebugControllerCount = 0

    private let debugID = KeyboardViewController.allocateDebugID()

    private static func allocateDebugID() -> Int {
        nextDebugID += 1
        activeDebugControllerCount += 1
        return nextDebugID
    }

    // MARK: - Handler

    // English stays on when the keyboard hides or another controller takes over, until EN is
    // pressed again or the process ends.
    static let languageMode = LanguageMode()

    private var handler: KeyboardInputHandler!
    private var latestRenderState = KeyboardViewController.emptyRenderState
    private var latestRomanHint = ""
    private var englishSuggestions: [String] = []
    // The saved personal words file (App Group). Kept across teardown so a rebuilt session gets
    // the same list; nil when the shared container is unavailable.
    private let personalWords = PersonalWordsStore.appGroup()
    // The learned words file (App Group) and the words the last session had. Kept across teardown
    // so a rebuilt session starts from them; nil when the shared container is unavailable.
    private let learnedWords = LearnedWordsStore.appGroup().map { LearnedWordsSync(store: $0) }
    // The next-word row the handler emitted last, for the chrome to draw.
    private var nextWordRow: IosNextWordRow?
    // The Settings switch for the next-word row (App Group), read each time the keyboard appears.
    private var nextWordEnabled = NextWordPreference().isEnabled
    // The light/dark choice the ◐ icon shows, read each time the keyboard appears.
    private var appearance = KeyboardAppearancePreference().appearance
    // Where the choice is stored (App Group); the app's Settings reads the same key. Injectable
    // for tests.
    var appearancePreference = KeyboardAppearancePreference()
    // The Forget card and its Undo notice; nil while the keyboard is torn down.
    private var forgetFlow: ForgetFlow?
    // The long-pressed word's frame in the root view, where the card goes.
    private var forgetAnchor = CGRect.zero
    // The emoji panel's states, and the proxy that points the handler at the app or the emoji
    // search; nil while the keyboard is torn down. Its views and data come on the first ☺ tap.
    private var emoji: EmojiFlow?
    var emojiMode: EmojiMode { emoji?.mode ?? .closed }
    // Voice typing, made on the first microphone tap; nil in a build without a speech engine.
    private var voice: VoiceDictation?
    private var voiceDocument: AnyHashable?
    private var voiceIsActive: Bool { voice?.isActive == true }
    private var followSpokenWords: DispatchWorkItem?
    private static let spokenWordsPause: TimeInterval = 0.5
    private static let englishTypingPause: TimeInterval = 0.7

    // MARK: - Layout

    // Stored so viewSafeAreaInsetsDidChange can update it when the home indicator
    // appears/disappears (e.g. on iPhone X or on iPad when the bar changes).
    private var heightConstraint: NSLayoutConstraint!

    // Which chrome rows are currently reserved. Starts collapsed: the keyboard
    // appears keys-only and grows only when a mode has row content.
    private var chromeRows: KeyboardChrome.Rows = .none

    var isIPad: Bool { traitCollection.userInterfaceIdiom == .pad }
    var layoutMetrics: KeyboardLayoutMetrics {
        KeyboardLayoutMetrics(device: isIPad ? .pad : .phone)
    }

    // Tags shared with KeyboardLayerFactory. Both globe and EN are ALWAYS
    // visible now (ADR-0022) — the globe must always offer keyboard switching.
    static let globeKeyTag = globeKeyViewTag
    static let enKeyTag    = 998

    private var layerActions: KeyboardLayerActions {
        KeyboardLayerActions(
            letter: #selector(letterTapped(_:)),
            literal: #selector(literalKeyTapped(_:)),
            backspace: #selector(backspaceTapped),
            space: #selector(spaceTapped),
            returnKey: #selector(returnTapped),
            togglePanel: #selector(togglePanelTapped),
            shift: #selector(shiftTapped),
            toggleEnglish: #selector(toggleEnglishTapped),
            numeric: #selector(numericTapped),
            symbols: #selector(symbolsTapped),
            abc: #selector(abcTapped),
            emoji: #selector(emojiTapped)
        )
    }

    // MARK: - Views

    private var stripView: StripView!
    private var candidateRowView: (UIView & KeyboardCandidateRowDisplaying)!
    private var qwertyView: UIView!
    private var numericView: UIView!
    private var symbolsView: UIView!
    private var rootView: KeyboardRootView!
    // The slide gestures on the space keys of the current layers, and the one haptic generator
    // they share. Dropped with the layers on teardown.
    private var spaceSlides: [SpaceSlideGesture] = []
    private let slideHaptic = UISelectionFeedbackGenerator()

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupKeyboardResources(reason: "launch")
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(voiceOverStatusChanged),
            name: UIAccessibility.voiceOverStatusDidChangeNotification,
            object: nil
        )
    }

    deinit {
        Self.activeDebugControllerCount -= 1
        logMemory("deinit vc=\(debugID) active=\(Self.activeDebugControllerCount)")
    }

    // The light/dark choice from Settings, read each time the keyboard appears. `.unspecified`
    // follows the phone; light and dark win over the phone and over the host field's request.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        nextWordEnabled = NextWordPreference().isEnabled
        applyAppearance(appearancePreference.appearance)
        // The app's saved-words list may have edited the file since the keyboard last looked.
        if let handler, let words = personalWords?.loadIfChanged() {
            handler.setPersonalWords(words)
        }
        handler?.keyboardWillAppear()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ensureKeyboardResources()
        logMemory("viewDidAppear vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        handler?.focusIn()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        logMemory("viewWillDisappear vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        voice?.abandon()
        endForget()
        emoji?.close()
        handler?.saveLearnedWords()
        handler?.focusOut()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        logMemory("viewDidDisappear vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        teardownKeyboardResources()
        logMemory("after teardown vc=\(debugID) active=\(Self.activeDebugControllerCount)")
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        logMemory("didReceiveMemoryWarning vc=\(debugID) active=\(Self.activeDebugControllerCount)")
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        heightConstraint?.constant = keyboardHeight(rows: chromeRows)
    }

    // MARK: - Chrome collapse / expand

    // Total keyboard height for the current chrome state. Keys keep the same
    // height in every state; only the chrome rows add height above them.
    private func keyboardHeight(rows: KeyboardChrome.Rows) -> CGFloat {
        let chromeHeight: CGFloat
        switch rows {
        case .none:
            chromeHeight = 0
        case .stripOnly:
            chromeHeight = layoutMetrics.stripHeight
        case .candidateOnly:
            chromeHeight = layoutMetrics.candidateRowHeight
        case .stripAndCandidate:
            chromeHeight = layoutMetrics.stripHeight + layoutMetrics.candidateRowHeight
        }
        return layoutMetrics.idleKeyboardHeight + chromeHeight + view.safeAreaInsets.bottom
    }

    // Applies row constraints and host height together. Only acts on a real
    // transition, so per-keystroke renders do not re-trigger the animation.
    private func setChromeRows(_ rows: KeyboardChrome.Rows, animated: Bool) {
        guard rows != chromeRows else { return }
        chromeRows = rows
        guard let rootView, let heightConstraint else { return }
        rootView.setChromeRows(rows)
        heightConstraint.constant = keyboardHeight(rows: rows)
        guard animated else { view.layoutIfNeeded(); return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.view.layoutIfNeeded()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // The globe is ALWAYS visible (ADR-0022): gating it on
        // needsInputModeSwitchKey hid it on iPad / iPhone X-class devices and
        // got the app rejected under Guideline 4.4.1. EN stays visible too.
        let visibility = SwitchKeyVisibility(needsInputModeSwitchKey: needsInputModeSwitchKey)
        view.allDescendants(tag: Self.globeKeyTag).forEach { $0.isHidden = visibility.globeHidden }
        view.allDescendants(tag: Self.enKeyTag).forEach { $0.isHidden = visibility.englishHidden }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        emoji?.textDidChange()
        if voiceIsActive, documentIdentifier != voiceDocument { voice?.abandon() }
        voice?.fieldChanged()
        if voice?.isShowingWords == true, handler?.isSettled == true {
            followSpokenWordsAtAPause()
        } else {
            followSpokenWords?.cancel()
            handler?.textDidChange()
        }
        forgetFlow?.textChanged()
    }

    // TEMPORARY: device-only memory probe for diagnosing System Khmer Fallback.
    // Remove after the current jetsam investigation is resolved.
    private func logMemory(_ label: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            NSLog("MEM %@ unavailable kern_return=%d", label, result)
            return
        }

        let footprintMB = Double(info.phys_footprint) / 1_048_576.0
        let availableMB = Double(os_proc_available_memory()) / 1_048_576.0
        NSLog("MEM %@ footprint=%.1f MB headroom=%.1f MB", label, footprintMB, availableMB)
    }

    // MARK: - Handler Callbacks

    private func setupKeyboardResources(reason: String) {
        logMemory("\(reason) vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        let session = KeyboardSession()
        // Register an optional provider (no-op in the OSS build), then honor the saved Standard/Smart
        // choice (shared App Group). Inert without a registered provider, so the OSS build stays Standard.
        AiModelArming.armIfNeeded()
        session.setModelMode(SmartModePreference().isEnabled)
        // Saved personal words rank first (★). After setModelMode, which rebuilds the session.
        if let words = personalWords?.load() {
            _ = session.setPersonalWords(words.map { IosPersonalWord(roman: $0.roman, khmer: $0.khmer) })
        }
        // The learned words the previous session had (a rebuild after the keyboard hid).
        learnedWords?.carry(into: session)
        logMemory("after KeyboardSession() vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        // One handler for the app's field and the emoji search: the router says which it edits.
        let router = RoutingTextProxy(app: DocumentProxyWrapper(textDocumentProxy))
        handler = KeyboardInputHandler(proxy: router, session: session, languageMode: Self.languageMode)
        handler.currentDocument = { [weak self] in self?.documentIdentifier }
        handler.personalWordsStore = personalWords
        handler.learnedWords = learnedWords
        handler.hasFullAccess = { [weak self] in self?.hasFullAccess ?? false }
        setupLayout()
        logMemory("after layout vc=\(debugID) active=\(Self.activeDebugControllerCount)")
        wireHandlerCallbacks()
        wireForgetCard()
        wireEmoji(router: router)
    }

    private func ensureKeyboardResources() {
        guard handler == nil || rootView == nil else { return }
        setupKeyboardResources(reason: "rebuild")
        // viewWillAppear ran before the rebuild, with no handler to tell.
        handler.keyboardWillAppear()
    }

    private func teardownKeyboardResources() {
        guard handler != nil || rootView != nil else { return }

        if let handler { KeyboardResourceTeardown.releaseCallbacks(of: handler) }
        if let emoji {
            KeyboardResourceTeardown.releaseCallbacks(of: emoji)
            emoji.close()
        }
        emoji = nil
        voice?.abandon()
        voice = nil
        followSpokenWords?.cancel()
        endForget()
        forgetFlow = nil
        forgetAnchor = .zero

        if let rootView {
            KeyboardResourceTeardown.releaseInteractions(in: rootView)
            rootView.removeFromSuperview()
        }

        heightConstraint?.isActive = false
        handler = nil
        heightConstraint = nil
        spaceSlides = []
        stripView = nil
        candidateRowView = nil
        qwertyView = nil
        numericView = nil
        symbolsView = nil
        rootView = nil
        chromeRows = .none
        latestRenderState = Self.emptyRenderState
        latestRomanHint = ""
        nextWordRow = nil
    }

    private func wireHandlerCallbacks() {
        handler.onTransition = { [weak self] state in
            guard let self else { return }
            self.rootView?.apply(state)
            let isCharPick = state == .charPick
            self.rootView?.allDescendants(ofType: GlassKeyButton.self)
                .filter { $0.title(for: .normal) == "✦" }
                .forEach { $0.isGlassActive = isCharPick }
            self.renderChrome(state: self.latestRenderState, romanHint: self.latestRomanHint)
        }
        handler.onRender = { [weak self] state, romanHint in
            guard let self else { return }
            self.latestRenderState = state
            self.latestRomanHint = romanHint
            self.renderChrome(state: state, romanHint: romanHint)
        }
        handler.onStripClear = { [weak self] in
            guard let self else { return }
            self.latestRenderState = Self.emptyRenderState
            self.latestRomanHint = ""
            self.renderChrome(state: Self.emptyRenderState, romanHint: "")
        }
        handler.onEnglishModeChanged = { [weak self] isEnglish in
            guard let self else { return }
            self.view.allDescendants(tag: Self.enKeyTag)
                .compactMap { $0 as? GlassKeyButton }
                .forEach { $0.isGlassActive = isEnglish }
            self.applyEnglishShift()
            self.renderChrome(state: Self.emptyRenderState, romanHint: "")
        }
        handler.onShiftChanged = { [weak self] _ in self?.applyEnglishShift() }
        handler.onSpellChanged = { [weak self] spell in
            guard let self, let spell else { return }
            self.rootView?.renderSpell(roman: spell.target.roman, snapshot: spell.snapshot, notice: spell.notice)
        }
        handler.onNextWordRow = { [weak self] row in
            guard let self else { return }
            self.forgetFlow?.rowChanged()
            self.nextWordRow = row
            self.renderChrome(state: self.latestRenderState, romanHint: self.latestRomanHint)
        }
        handler.onEnglishSuggestions = { [weak self] words in
            guard let self else { return }
            self.englishSuggestions = words
            self.renderChrome(state: self.latestRenderState, romanHint: self.latestRomanHint)
        }
    }

    private func renderChrome(state: IosRenderState, romanHint: String) {
        let keyboardState = handler.keyboardState
        // Spell mode owns the strip and the keys; renders arriving meanwhile wait in
        // latestRenderState until it closes (onTransition redraws then).
        let presentation = KeyboardChrome.presentation(
            isEnglish: handler.isEnglishMode,
            // A spoken English word is no typed word: the recorder stays.
            typingEnglishWord: handler.isTypingEnglishWord && !voiceIsActive,
            keyboardState: keyboardState,
            romanHint: romanHint,
            state: state,
            emoji: emojiMode
        )
        setChromeRows(presentation.rows, animated: true)
        rootView?.setSmartKey(composing: SmartKeyTouchRule.rests(presentation), state: keyboardState)
        switch presentation {
        case .spell:
            return
        case .hidden:
            rootView?.clearStrip()
        case .quickAccess:
            rootView?.showIdleChrome(
                content: SuggestionRowSpec.content(row: nextWordRow, nextWordEnabled: nextWordEnabled),
                appearance: appearance,
                activeTool: nil,
                onTool: { [weak self] tool in self?.idleToolTapped(tool) },
                onWordTapped: { [weak self] word in
                    self?.endForget()
                    self?.voiceFirst { self?.handler?.acceptPrediction(word) }
                },
                onWordLongPress: { [weak self] item, anchor in
                    self?.forgetAnchor = anchor
                    self?.forgetFlow?.longPress(item)
                }
            )
        case .charPickQuickAccess:
            rootView?.showCharPickEmpty()
        case .englishIdle:
            rootView?.showEnglishIdle(appearance: appearance) { [weak self] tool in self?.idleToolTapped(tool) }
        case .englishSuggestions:
            rootView?.showEnglishSuggestions(englishSuggestions) { [weak self] word in
                self?.endForget()
                self?.handler?.selectEnglishSuggestion(word)
            }
        case .composition, .charPickCandidates:
            rootView?.render(state, romanHint: romanHint, keyboardState: keyboardState, romanCursor: handler.romanCursor)
        case .emojiPanel:
            rootView?.showEmojiPanelChrome(appearance: appearance) { [weak self] tool in self?.idleToolTapped(tool) }
        case .emojiSearch:
            // Row 1: the word being typed in Khmer (its first spelling), then its roman in grey;
            // row 2: the results only (never the phrase wheel), Khmer spellings then English.
            guard let emoji else { return }
            emoji.compositionChanged(romanHint: romanHint, spellings: EmojiFlow.spellings(of: state))
            rootView?.showEmojiSearch(
                query: emoji.display, results: emoji.results
            ) { [weak self] picked in self?.emoji?.select(picked) }
        }
        switch presentation {
        case .quickAccess where voiceIsActive: rootView?.showVoiceRecorder(over: .strip)
        case .englishIdle where voiceIsActive: rootView?.showVoiceRecorder(over: .candidateRow)
        default: rootView?.showVoiceRecorder(over: nil)
        }
    }

    // MARK: - Voice typing

    private func startVoice() {
        guard let support = VoiceSupport.installed else { return }
        guard support.microphoneAllowed() else { return openApp(.microphone) }
        // The microphone also sits over the emoji panel, which makes way.
        if emojiMode != .closed { emoji?.abcTapped() }
        if voice == nil { voice = makeVoice(support) }
        voiceDocument = documentIdentifier
        voice?.start()
    }

    private func makeVoice(_ support: VoiceSupport) -> VoiceDictation {
        let recognizer = support.makeRecognizer(view)
        let dictation = VoiceDictation(
            recognizer: recognizer,
            field: MarkedTextVoiceField(textDocumentProxy),
            canWrite: { [weak self] in self?.handler?.isSettled == true },
            now: { ProcessInfo.processInfo.systemUptime },
            onActiveChange: { [weak self] in self?.voiceChanged(active: $0) }
        )
        recognizer.onPartial = { [weak self, weak dictation] text in
            dictation?.heard(partial: text)
            if dictation?.isShowingWords == true { self?.followSpokenWordsAtAPause() }
        }
        recognizer.onSettled = { [weak dictation] in dictation?.heard(settled: $0) }
        recognizer.onFailed = { [weak self, weak dictation] why in
            dictation?.failed()
            // Allowed once, then turned off in the phone's Settings.
            if why == .microphoneNotAllowed { self?.openApp(.microphone) }
        }
        recognizer.onLevel = { [weak self, weak dictation] level in
            guard let dictation else { return }
            dictation.heard(level: level)
            self?.rootView?.voiceRecorderView.addBar(dictation.loudness.height)
            self?.rootView?.voiceRecorderView.setElapsed(dictation.elapsed)
        }
        return dictation
    }

    // The recorder comes or goes.
    private func voiceChanged(active: Bool) {
        guard let handler, let rootView else { return }
        if active {
            let recorder = rootView.voiceRecorderView
            recorder.reset()
            recorder.onStop = { [weak self] in self?.voice?.stop() }
            recorder.onCancel = { [weak self] in self?.voice?.cancel() }
        }
        renderChrome(state: latestRenderState, romanHint: latestRomanHint)
        if !active {
            followSpokenWords?.cancel()
            handler.refreshNextWordRow()
        }
    }

    // Spoken words change the text all the time; the next-word row follows at a pause, so it
    // holds still while the person talks.
    private func followSpokenWordsAtAPause() {
        followSpokenWords?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.handler?.textDidChange() }
        followSpokenWords = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.spokenWordsPause, execute: work)
    }

    // Words said before a key land before it.
    private func voiceFirst(_ key: @escaping () -> Void) {
        if let voice { voice.beforeKey(key) } else { key() }
    }

    // The emoji panel and Suggest Character need the rows the recorder uses.
    private func stopVoiceThen(_ action: @escaping () -> Void) {
        if let voice { voice.stopThen(action) } else { action() }
    }

    // English letters go straight into the field, so voice waits for the word to end.
    private func typeKey(_ key: @escaping (KeyboardInputHandler) -> Void) {
        voiceFirst { [weak self] in
            guard let self, let handler else { return }
            key(handler)
            if handler.isEnglishMode { voice?.holdOff(Self.englishTypingPause) }
        }
    }

    // MARK: - Emoji panel

    // ☺: opens the panel (from search, back to the panel).
    @objc func emojiTapped() { endForget(); stopVoiceThen { [weak self] in self?.emoji?.emojiKeyTapped() } }

    private func wireEmoji(router: RoutingTextProxy) {
        let flow = EmojiFlow(router: router)
        flow.handler = handler
        flow.currentDocument = { [weak self] in self?.documentIdentifier }
        flow.onChange = { [weak self] in self?.emojiChanged() }
        emoji = flow
    }

    // The app field's identity. Read through Objective-C: before the host connects (and in tests)
    // the proxy has none, which the non-optional Swift UUID would trap on.
    private var documentIdentifier: AnyHashable? {
        let proxy = textDocumentProxy as AnyObject
        let getter = NSSelectorFromString("documentIdentifier")
        guard proxy.responds(to: getter) else { return nil }
        return proxy.perform(getter)?.takeUnretainedValue() as? NSUUID
    }

    // Draws the flow: builds the views on the first open, shows the mode, refreshes the grid when
    // its sections changed, and redraws the chrome rows.
    private func emojiChanged() {
        guard let emoji, let rootView else { return }
        if emoji.mode != .closed { installEmojiViewsIfNeeded(in: rootView) }
        rootView.setEmojiMode(emoji.mode)
        if emoji.mode == .panel, let panel = rootView.emojiPanelView, panel.sections != emoji.sections {
            panel.show(emoji.sections)
        }
        renderChrome(state: latestRenderState, romanHint: latestRomanHint)
    }

    private func installEmojiViewsIfNeeded(in rootView: KeyboardRootView) {
        guard rootView.emojiPanelView == nil else { return }
        let panel = EmojiPanelView(metrics: layoutMetrics, isIPad: isIPad)
        panel.onEmoji = { [weak self] picked in
            self?.endForget()
            self?.emoji?.select(picked)
        }
        panel.onABC = { [weak self] in self?.emoji?.abcTapped() }
        // Built after wireBackspaceButtons ran over the key layers.
        wireBackspace(panel.backspaceKey)
        let searchBar = EmojiSearchBarView()
        searchBar.onTap = { [weak self] in self?.emoji?.searchTapped() }
        let searchField = EmojiSearchFieldView()
        searchField.onBack = { [weak self] in self?.emoji?.backTapped() }
        rootView.installEmojiViews(panel: panel, searchBar: searchBar, searchField: searchField)
    }

    // ◐ appearance, ⚙ settings and ✎ saved words in the idle pill. ⚙ and ✎ open the KhmerIME app.
    // 🌐 is handled by UIKit: wireGlobeButtons sends its touches to handleInputModeList.
    func idleToolTapped(_ tool: IdleTool) {
        switch tool {
        case .globe:
            break
        case .appearance:
            // From the stored choice: Settings may have changed it since the keyboard last looked.
            let next = appearancePreference.appearance.next
            appearancePreference.set(next)
            applyAppearance(next)
        case .voice, .settings, .savedWords:
            // iOS then lets the keyboard open nothing and record nothing.
            guard hasFullAccess else { forgetFlow?.tell(VoiceCopy.needsFullAccess); return }
            endForget()
            if let link = AppLink(tool: tool) { openApp(link) } else { startVoice() }
        }
    }

    // Opens the KhmerIME app on `link`, through the responder chain (see ResponderChainOpener).
    func openApp(_ link: AppLink) {
        ResponderChainOpener.open(link.url, from: self)
    }

    // Switches the look in place: the style and backdrop change on the live views, so the keyboard
    // keeps its height and rows. Closes any open Forget card, then redraws the chrome so the ◐
    // icon shows the new choice.
    func applyAppearance(_ appearance: KeyboardAppearance) {
        self.appearance = appearance
        overrideUserInterfaceStyle = appearance.interfaceStyle
        view.backgroundColor = appearance.backdropColor ?? .clear
        endForget()
        // Before the first render there is no chrome to redraw; focusIn draws it with this look.
        guard handler != nil, rootView != nil, chromeRows != .none else { return }
        renderChrome(state: latestRenderState, romanHint: latestRomanHint)
    }

    // The host height constraint's constant, for tests that check the look switch keeps the height.
    var keyboardHeightConstant: CGFloat? { heightConstraint?.constant }

    private static let emptyRenderState = IosRenderState(
        candidates: [], selectedIndex: nil, preedit: "", segments: [],
        focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false,
        segmentEditIndex: nil, phraseCandidates: [], selectedPhraseIndex: 0
    )

    // MARK: - Key Actions (forward to handler)

    // Every key and every tap outside the Forget card ends the card and the notice first, so a
    // forget never runs on a context that has moved on.
    @objc func toggleEnglishTapped()   { endForget(); voiceFirst { [weak self] in self?.handler?.toggleEnglish() } }

    @objc func letterTapped(_ sender: UIButton) {
        endForget()
        guard let ch = sender.title(for: .normal)?.lowercased(), !ch.isEmpty else { return }
        typeKey { $0.sendChar(ch) }
    }

    @objc func literalKeyTapped(_ sender: UIButton) {
        endForget()
        guard let ch = sender.title(for: .normal), !ch.isEmpty else { return }
        typeKey { $0.sendLiteralKeycap(ch) }
    }

    @objc func backspaceTapped()   { endForget(); voiceFirst { [weak self] in self?.handler?.backspaceTapped() } }
    @objc func spaceTapped()       { endForget(); voiceFirst { [weak self] in self?.handler?.spaceTapped() } }
    @objc func returnTapped()      { endForget(); voiceFirst { [weak self] in self?.handler?.returnTapped() } }
    @objc func togglePanelTapped() { endForget(); stopVoiceThen { [weak self] in self?.handler?.togglePanel() } }
    @objc func shiftTapped()       { endForget(); handler?.tapShift(now: ProcessInfo.processInfo.systemUptime) }

    // English mode turns ✦ into Shift and follows its case on the letter keys;
    // Khmer mode restores ✦ and capital keycaps. Redrawn in place.
    private func applyEnglishShift() {
        guard let qwertyView, let handler else { return }
        KeyboardLayerFactory(
            metrics: layoutMetrics,
            isIPad: isIPad,
            target: self,
            globeKeyTag: Self.globeKeyTag,
            enKeyTag: Self.enKeyTag,
            actions: layerActions
        ).applyEnglishShift(handler.isEnglishMode ? handler.shiftState : nil, to: qwertyView)
    }
    @objc func numericTapped()     { endForget(); handler?.switchLayer(to: .numeric) }
    @objc func symbolsTapped()     { endForget(); handler?.switchLayer(to: .symbols) }
    @objc func abcTapped()         { endForget(); handler?.switchLayer(to: .qwerty) }

    private func endForget() {
        forgetFlow?.reset()
    }

    // MARK: - Forget card

    // A long-press on a learned word or a ★ chip opens the card under it; ForgetFlow decides what
    // shows and the root view draws it.
    private func wireForgetCard() {
        forgetFlow = ForgetFlow(
            schedule: { delay, block in
                let work = DispatchWorkItem(block: block)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                return { work.cancel() }
            },
            forget: { [weak self] target, done in
                guard let self else { return done(nil) }
                self.forget(target, done: done)
            },
            context: { [weak self] in self?.textDocumentProxy.documentContextBeforeInput },
            onChange: { [weak self] ui in
                guard let self else { return }
                self.rootView?.showForget(ui, anchor: self.forgetAnchor)
            }
        )
        rootView.onSavedForgetRequest = { [weak self] word, anchor in
            self?.forgetAnchor = anchor
            self?.forgetFlow?.longPressSaved(word)
        }
        let card = rootView.forgetCardView
        card.onForget = { [weak self] in self?.forgetFlow?.confirm() }
        card.onDismiss = { [weak self] in self?.forgetFlow?.dismiss() }
        card.onUndo = { [weak self] in self?.forgetFlow?.undo() }
    }

    // A learned pair goes on the session queue; a saved word needs Full Access and is written off
    // the main thread. `done` gets the Undo, or nil when nothing was forgotten.
    private func forget(_ target: ForgetTarget, done: @escaping (ForgetFlow.Restore?) -> Void) {
        guard let handler else { return done(nil) }
        switch target {
        case .learned(let word):
            handler.forgetLearned(word) { [weak self] pair in
                done(pair.map { pair in { self?.handler?.restoreLearned(pair) } })
            }
        case .saved(let word):
            handler.forgetSaved(word) { [weak self] removal in
                done(removal.map { removal in { self?.handler?.restoreSaved(removal) } })
            }
        }
    }

    // MARK: - Strip Callbacks

    private func setupStripCallbacks() {
        stripView.onKhmerRowTapped = { [weak self] in
            self?.endForget()
            self?.handler?.commitComposition()
        }
        stripView.onKhmerRowLongPressed = { [weak self] in
            self?.endForget()
            self?.handler?.togglePanel()
        }
        stripView.onSegmentFocused = { [weak self] index in
            self?.endForget()
            self?.handler?.chipTapped(at: index)
        }
        stripView.onSpellTapped = { [weak self] in
            self?.endForget()
            self?.voice?.stop()
            self?.handler?.openSpellMode()
        }

        let spellStrip = rootView.spellStripView
        spellStrip.onCancel = { [weak self] in self?.handler?.cancelSpelling() }
        spellStrip.onSave = { [weak self] in self?.handler?.saveSpelling() }
        spellStrip.onSetCursor = { [weak self] index in
            self?.handler?.editSpelling { $0.setCursor(index: UInt32(index)) }
        }
        spellStrip.onSelectSyllable = { [weak self] index in
            self?.handler?.editSpelling { $0.selectSyllable(index: UInt32(index)) }
        }

        let spellKeys = rootView.spellKeyAreaView
        spellKeys.onTab = { [weak self] tab in self?.handler?.editSpelling { $0.setTab(tab: tab) } }
        spellKeys.onPart = { [weak self] index in self?.handler?.selectSpellPart(at: index) }
        spellKeys.onText = { [weak self] text in self?.handler?.editSpelling { $0.press(text: text) } }
        spellKeys.onCoeng = { [weak self] in self?.handler?.editSpelling { $0.toggleCoeng() } }
        spellKeys.onBackspace = { [weak self] in self?.handler?.editSpelling { $0.backspace() } }
    }

    // MARK: - Layout

    private func setupLayout() {
        let hierarchy = KeyboardViewHierarchyBuilder(
            metrics: layoutMetrics,
            isIPad: isIPad,
            target: self,
            globeKeyTag: Self.globeKeyTag,
            enKeyTag: Self.enKeyTag,
            actions: layerActions
        ).build(
            candidateSelection: { [weak self] index in
                self?.endForget()
                self?.handler?.selectCandidate(at: index)
            },
            phraseSelection: { [weak self] index in
                self?.endForget()
                self?.handler?.selectPhrase(at: index)
            },
            phraseCommit: { [weak self] index in
                self?.endForget()
                self?.handler?.commitPhrase(at: index)
            },
            idleRowLongPress: { [weak self] in
                self?.togglePanelTapped()
            }
        )

        stripView = hierarchy.stripView
        candidateRowView = hierarchy.candidateRowView
        qwertyView = hierarchy.qwertyView
        numericView = hierarchy.numericView
        symbolsView = hierarchy.symbolsView
        rootView = hierarchy.rootView

        setupStripCallbacks()
        wireBackspaceButtons()
        wireHintKeys()
        wireSpaceSlide()
        wireGlobeButtons()
        heightConstraint = KeyboardHostLayout.install(
            rootView: rootView,
            in: view,
            metrics: layoutMetrics,
            safeAreaBottom: view.safeAreaInsets.bottom
        )
        // rootView starts with its chrome collapsed, so the host begins at idle
        // height — keys-only — and expands on the first keystroke.
        heightConstraint.constant = keyboardHeight(rows: .none)
    }

    // Sliding on the space key moves the cursor (the roman cursor while composing, else the app's
    // caret). Each layer's space key gets its own gesture; VoiceOver keeps the key tap-only.
    private func wireSpaceSlide() {
        spaceSlides = rootView.allDescendants(tag: KeyboardLayerFactory.spaceKeyTag)
            .compactMap { $0 as? UIButton }
            .map { key in
                SpaceSlideGesture(button: key, haptic: slideHaptic) { [weak self] direction in
                    guard let self else { return false }
                    endForget()
                    guard voiceIsActive else { return handler?.moveCursor(direction) ?? false }
                    voiceFirst { [weak self] in _ = self?.handler?.moveCursor(direction) }
                    return true
                }
            }
    }

    @objc private func voiceOverStatusChanged() {
        let enabled = !UIAccessibility.isVoiceOverRunning
        spaceSlides.forEach { $0.setEnabled(enabled) }
    }

    // A hold on a hinted key (a digit on Q-P, a mark on A-M) inserts it through the keycap path,
    // which commits a word in progress first and, in Suggest Character, inserts without committing.
    private func wireHintKeys() {
        rootView.allDescendants(tag: KeyboardLayerFactory.letterKeyTag)
            .compactMap { $0 as? GlassKeyButton }
            .forEach { key in
                key.onHintLongPress = { [weak self] hint in
                    self?.endForget()
                    self?.voiceFirst { self?.handler?.sendLiteralKeycap(hint) }
                }
            }
    }

    private func wireBackspaceButtons() {
        rootView.allDescendants(ofType: BackspaceButton.self).forEach(wireBackspace)
    }

    private func wireBackspace(_ btn: BackspaceButton) {
        btn.onTap = { [weak self] in
            self?.backspaceTapped()
        }
        btn.onHoldFire = { [weak self] in
            self?.endForget()
            self?.voiceFirst { self?.handler?.backspaceHoldFired() }
        }
        btn.onHoldEnd  = { [weak self] in self?.voiceFirst { self?.handler?.backspaceHoldEnded() } }
    }

    // Wire every globe key (one per layer) to UIKit's built-in next-keyboard
    // handling: handleInputModeList(from:with:) on .allTouchEvents. UIKit calls
    // it with a LIVE event and itself decides tap vs long-press — a tap advances
    // to the next keyboard, a long press shows the system picker anchored at the
    // button. (A custom timer that stashed the touchesBegan event failed: a
    // UIEvent captured then is stale 0.5s later, so the picker never appeared.)
    private func wireGlobeButtons() {
        rootView.allDescendants(tag: Self.globeKeyTag)
            .compactMap { $0 as? UIButton }
            .forEach { btn in
                btn.removeTarget(nil, action: nil, for: .allTouchEvents)
                btn.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            }
    }
}

// MARK: - Key-press feedback

// The controller's own view IS the extension's UIInputView. Conforming here (not on
// KeyboardRootView, which is a plain subview) is what lets UIDevice.playInputClick()
// — called from GlassKeyButton.touchesBegan — actually emit the user's configured
// keyboard sound/haptic, WITHOUT changing the custom layout. Requires Full Access and
// the user's keyboard-feedback setting; otherwise it silently no-ops.
extension KeyboardViewController: UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
