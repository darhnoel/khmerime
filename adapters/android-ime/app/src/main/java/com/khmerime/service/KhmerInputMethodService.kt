package com.khmerime.service

import com.khmerime.views.GlassColorSpec
import com.khmerime.emoji.EmojiCatalog
import com.khmerime.emoji.EmojiGrid
import com.khmerime.emoji.EmojiPanelEvent
import com.khmerime.emoji.EmojiPanelFlow
import com.khmerime.emoji.EmojiPanelKey
import com.khmerime.emoji.EmojiPanelMode
import com.khmerime.emoji.EmojiPanelSpec
import com.khmerime.emoji.EmojiSearchInput
import com.khmerime.input.RoutingTextProxy
import com.khmerime.views.ChevronBackView
import com.khmerime.views.EmojiPanelView
import com.khmerime.views.EmojiSearchFieldView
import android.app.TaskStackBuilder
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import com.khmerime.input.ForgetFlow
import com.khmerime.input.ForgetTarget
import com.khmerime.input.ForgetUi
import com.khmerime.input.InputConnectionProxy
import com.khmerime.input.resolveEnterBehavior
import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.KhmerSpellEditor
import com.khmerime.input.LanguageMode
import com.khmerime.input.LearnedWordsStore
import com.khmerime.input.LearnedWordsSync
import com.khmerime.input.LearningPolicy
import com.khmerime.input.NextWordRow
import com.khmerime.input.PersonalWordsStore
import com.khmerime.input.SpellSnapshot
import com.khmerime.input.SpellTarget
import com.khmerime.input.NextWordItem
import com.khmerime.input.NextWordPreference
import com.khmerime.input.SmartModePreference
import com.khmerime.input.KeyboardAppearance
import com.khmerime.input.KeyboardAppearancePreference
import com.khmerime.views.keyboardContext
import com.khmerime.input.KhmerDispatcher
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.QueuedDispatcher
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.KeyboardState
import com.khmerime.input.ShiftState
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardLayer
import com.khmerime.layout.KeyboardLayerSpec
import com.khmerime.layout.SmartKeyTarget
import com.khmerime.layout.SmartKeyTouchRule
import com.khmerime.layout.KeyboardPresentationSpec
import com.khmerime.layout.KeyRedraw
import com.khmerime.layout.ShownKeys
import com.khmerime.layout.KhmerInputChrome
import com.khmerime.layout.KhmerInputChromePresentation
import com.khmerime.layout.KeyViewFactory
import com.khmerime.layout.KeyViewStyle
import com.khmerime.layout.QwertyCharacterGridLayout
import com.khmerime.layout.BottomInsetSpec
import com.khmerime.layout.AppLaunchPlan
import com.khmerime.layout.IdleTool
import com.khmerime.layout.IdleToolAction
import com.khmerime.layout.appLaunchPlan
import com.khmerime.layout.idleToolAction
import com.khmerime.layout.QuickAccessSpec
import com.khmerime.layout.RowContent
import com.khmerime.layout.SuggestionRowSpec
import com.khmerime.layout.SpellKeyRowSpec
import com.khmerime.views.BackspaceKeyView
import com.khmerime.views.ForgetCardView
import com.khmerime.views.GlassKeyViewFactory
import com.khmerime.views.GlassKeyView
import com.khmerime.views.KeyPreviewPopup
import com.khmerime.views.IdleToolPillView
import com.khmerime.views.PreeditStripView
import com.khmerime.views.SpellKeyAreaView
import com.khmerime.views.SpellStripView
import com.khmerime.views.SuggestionChipView
import com.khmerime.views.SuggestionStyle
import com.khmerime.views.TouchForwardingSpacer
import com.khmerime.views.TouchRegionForwarder
import com.khmerime.views.ViewPool
import com.khmerime.views.VoiceRecorderView
import com.khmerime.voice.InputConnectionVoiceField
import com.khmerime.voice.MicRecognizer
import com.khmerime.voice.VoiceDictation
import com.khmerime.voice.VoiceSupport
import com.khmerime.R
import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioManager
import android.graphics.Color
import android.graphics.Paint
import android.graphics.drawable.ColorDrawable
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.SystemClock
import android.view.Gravity
import android.view.LayoutInflater
import android.view.accessibility.AccessibilityManager
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

// KhmerInputMethodService
// =======================
// Android InputMethodService that wires KhmerInputHandler to the live
// InputConnection. The session is created once (service lifetime); the handler
// is re-created on each onStartInput so the proxy always points at the fresh
// InputConnection for the focused editor.
//
// To install on a real device the Rust crate must be cross-compiled for the
// device ABI. Use cargo-ndk:
//   cargo install cargo-ndk
//   rustup target add aarch64-linux-android
//   cargo ndk -t arm64-v8a -o app/src/main/jniLibs build
// then rebuild the APK.

class KhmerInputMethodService : InputMethodService() {

    // PROCESS-WIDE singleton. The IME framework recreates this service on each
    // keyboard show/hide, and a per-instance `KhmerImeSession()` rebuilt the full
    // lexicon+stats every time (~1.5s, measured). The session is the stateless
    // engine (per-editor state lives in the handler, rebuilt each onStartInput),
    // so it is safe to build ONCE per process and reuse. (Mirrors the iOS rule:
    // "A new Session must not reload the full lexicon.")
    private var handler: KhmerInputHandler? = null
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    private var candidateStrip: LinearLayout? = null
    private var keyboardLayer: LinearLayout? = null
    private var keyPreviewPopup: KeyPreviewPopup? = null
    private var preeditStrip: PreeditStripView? = null
    private var spellStrip: SpellStripView? = null
    private var systemBottomSpacer: View? = null
    private var candidateScroll: View? = null
    private var englishToolPill: IdleToolPillView? = null
    private var showingIdleKhmerTray = false

    // Voice typing, null in a build without a speech engine. The recorder takes the tool pill's
    // place while it is on: row 1 in Khmer, the one row in English.
    private var voiceRow: View? = null
    private var voiceRecorder: VoiceRecorderView? = null
    private var englishVoiceRecorder: VoiceRecorderView? = null
    private var voice: VoiceDictation? = null
    private val voiceActive: Boolean get() = voice?.isActive == true
    private val followSpokenWords = Runnable { handler?.externalTextDidChange() }

    // While voice typing is on, a spoken English word is no typed word: the recorder stays.
    private val typingEnglishWord: Boolean get() = !voiceActive && handler?.isTypingEnglishWord == true

    // The emoji panel (☺) and its search. `router` is the handler's proxy: the app's field, or the
    // search buffer while searching. The catalog loads on the first ☺ tap, off the main thread.
    private var router: RoutingTextProxy? = null
    private var emojiSearch: EmojiSearchInput? = null
    private var emojiMode = EmojiPanelMode.Closed
    private var emojiCatalog: EmojiCatalog? = null
    private var emojiCatalogLoading = false
    private var emojiPanel: EmojiPanelView? = null
    private var emojiSearchTop: View? = null
    private var emojiSearchQuery: EmojiSearchFieldView? = null
    private var emojiSearchBar: EmojiSearchFieldView? = null
    // The handler's last render while searching: its candidates are the spellings row 2 searches.
    private var emojiSearchState: KhmerRenderState? = null

    // A word is being typed: the ✦ key rests (dimmed) and its area types A (top half) and Z
    // (bottom half). The keys of the QWERTY layer that is showing.
    private var smartKeyResting = false
    private var smartKeyView: GlassKeyView? = null
    private var rowTwoFirstKey: View? = null
    private var rowThreeFirstLetterKey: View? = null
    private var currentLayer = KeyboardLayer.Qwerty
    // What the keys on screen show; null until the input view draws them.
    private var shownKeys: ShownKeys? = null
    // The light/dark mode the current input view was built in, and the context its views use.
    private var keyboardDark = false
    private var keyboardContext: Context = this

    // Saved personal words (filesDir/personal_words.tsv) and the word being spelled, if any.
    private val personalWords by lazy { PersonalWordsStore(filesDir) }
    private var spelling: Spelling? = null

    // Learned words (filesDir/learned_words.tsv) and the next-word row the handler emitted last.
    private val learnedWords by lazy { LearnedWordsSync(LearnedWordsStore(filesDir), sessionDispatcher, learnedWordsIo) }
    private var nextWordRow: NextWordRow? = null

    // The Forget card and its Undo notice (long-press a learned word or a ★ chip).
    private var forgetCard: ForgetCardView? = null
    private val forgetFlow = ForgetFlow(
        schedule = { delayMs, block -> sessionDispatcher.afterDelay(delayMs, block) },
        forget = ::forget,
        context = { handler?.textBeforeCaret },
        onChange = ::showForgetUi,
    )

    private class Spelling(val target: SpellTarget, val editor: KhmerSpellEditor, val keys: SpellKeyAreaView) {
        var snapshot: SpellSnapshot = editor.snapshot()
        // A line the strip shows in place of the roman (a failed Save); the next edit clears it.
        var notice: String? = null
    }

    private val candidateChipPool = ViewPool<SuggestionChipView>(
        createChild = {
            SuggestionChipView(keyboardContext).apply {
                // WRAP_CONTENT width: the chip sizes to its text so a whole-phrase card
                // shows the full phrase (SuggestionChipView.onMeasure); no fixed width.
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.MATCH_PARENT,
                ).apply {
                    topMargin = 4.dp()
                    bottomMargin = 4.dp()
                }
            }
        },
        addChild = { candidateStrip?.addView(it) },
        setVisible = { view, visible -> view.visibility = if (visible) View.VISIBLE else View.GONE },
        removeChild = { candidateStrip?.removeView(it) },
    )

    // ── IME lifecycle ──────────────────────────────────────────────────────────

    override fun onStartInput(info: EditorInfo, restarting: Boolean) {
        super.onStartInput(info, restarting)
        // A restart keeps the field, so voice typing goes on; another field ends it.
        if (!restarting) voice?.abandon()
        // A restart (same view, new field state) skips onFinishInput/onFinishInputView, so spell
        // mode is closed here too, and so is the emoji panel.
        leaveSpellMode()
        emojiEvent(EmojiPanelEvent.InputRestarted)
        // Wire the handler when the shared session is ready. If it's already built
        // (the common case after first launch) this runs synchronously; on the very
        // first open it defers until the background build lands — the keyboard shows
        // immediately and typing attaches a moment later. `handler == null` before
        // then makes keystrokes safe no-ops (see onKey paths).
        ensureSession({ s ->
            // still focused on the same editor?
            val ic = currentInputConnection ?: return@ensureSession
            val smart = SmartModePreference.isEnabled(this)
            sessionDispatcher.onSession { s.setModelMode(smart) }
            // A file that changed (learned openers on a first look, a Settings clear) redraws the
            // row once the session holds it.
            learnedWords.load(s) { handler?.refreshNextWordRow() }
            val proxy = RoutingTextProxy(InputConnectionProxy(ic))
            proxy.buffer.onChange = ::renderEmojiSearch
            router = proxy
            val learningAllowed = LearningPolicy.allowsLearning(info.inputType, info.imeOptions)
            handler = KhmerInputHandler(proxy, s, sessionDispatcher, languageMode = languageMode).also { h ->
                h.enterBehavior = resolveEnterBehavior(info.imeOptions, info.inputType)
                h.onRender = ::renderState
                h.onPendingDecode = ::renderPendingDecode
                h.onTransition = ::renderKeyboardState
                h.onSuggestCharacterReset = ::resetSuggestCharacterSuggestions
                h.onShiftChange = { relabelKeyboardLayer() }
                h.onEnglishSuggestions = ::renderEnglishSuggestions
                h.onNextWordRow = ::storeNextWordRow
                h.setLearningEnabled(learningAllowed)
                h.focusIn()
                emojiSearch = EmojiSearchInput(h, proxy, learningAllowed)
            }
            redrawKeysAfterFocus()
            syncPersonalWords()
            voice?.fieldChanged()
        }, mainHandler)
    }

    // Enter behavior is resolved by the shared, unit-tested resolveEnterBehavior()
    // in the input package. See CONTEXT.md "Editor Action".

    override fun onFinishInput() {
        voice?.abandon()
        leaveSpellMode()
        emojiEvent(EmojiPanelEvent.InputRestarted)
        handler?.focusOut()
        handler = null
        saveLearnedWords()
        super.onFinishInput()
    }

    // Fired when the cursor/selection changes — including when the host clears the
    // field externally (search-box ✖, select-all + delete). The handler resets the
    // composition + strip if our speculative roman no longer matches the field, so
    // stale suggestions don't linger after an external clear.
    override fun onUpdateSelection(
        oldSelStart: Int, oldSelEnd: Int, newSelStart: Int, newSelEnd: Int,
        candidatesStart: Int, candidatesEnd: Int,
    ) {
        super.onUpdateSelection(
            oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd,
        )
        voice?.fieldChanged()
        mainHandler.removeCallbacks(followSpokenWords)
        // Spoken words move the caret all the time; the next-word row follows at a pause, so it
        // holds still while the person talks.
        if (voiceActive && handler?.isSettled == true) {
            mainHandler.postDelayed(followSpokenWords, SPOKEN_WORDS_PAUSE_MS)
        } else {
            handler?.externalTextDidChange()
        }
        forgetFlow.textChanged()
    }

    // ── View creation ──────────────────────────────────────────────────────────

    override fun onCreateInputView(): View {
        // The framework builds a fresh input view on a config change (rotation,
        // theme switch) while this service instance lives on. Drop the
        // service-scoped chip pool's references to the previous view's chips so
        // the old hierarchy can be garbage-collected, and so sync() re-adds
        // chips to the new candidate strip instead of leaving them on the old.
        candidateChipPool.clear()
        closeSpelling()
        dropEmojiPanel()
        forgetFlow.reset()
        applyWindowBlur()
        // Every keyboard view is built from a context in the light/dark mode the user chose
        // in Settings (follow phone by default).
        // Follow phone keeps the plain service context, which tracks the phone as before.
        val appearance = KeyboardAppearancePreference.get(this)
        keyboardDark = appearance.isDark(systemDark())
        keyboardContext = if (appearance == KeyboardAppearance.System) this else keyboardContext(this, keyboardDark)
        val root = LayoutInflater.from(keyboardContext).inflate(R.layout.keyboard, null)
        // Tint over the window blur, like the iOS keyboard backdrop material.
        root.setBackgroundColor(GlassColorSpec.keyboardBackground(keyboardDark))
        preeditStrip = root.findViewById<PreeditStripView>(R.id.preedit_strip).also { strip ->
            strip.onSegmentFocused = { index -> handler?.focusSegment(index) }
            strip.onSpell = ::openSpellMode
            strip.onGlobeLongPress = ::showKeyboardPicker
        }
        spellStrip = root.findViewById<SpellStripView>(R.id.spell_strip).also { strip ->
            strip.onCancel = { leaveSpellMode() }
            strip.onSave = ::saveSpelling
            strip.onSetCursor = { index -> spellEdit { it.setCursor(index) } }
            strip.onSelectSyllable = { index -> spellEdit { it.selectSyllable(index) } }
        }
        candidateStrip = root.findViewById(R.id.candidate_strip)
        candidateScroll = root.findViewById(R.id.candidate_scroll)
        englishToolPill = root.findViewById<IdleToolPillView>(R.id.english_tool_pill).also { pill ->
            pill.onGlobeLongPress = ::showKeyboardPicker
        }
        voiceRow = root.findViewById(R.id.voice_row)
        voiceRecorder = root.findViewById<VoiceRecorderView>(R.id.voice_recorder).also(::wireRecorder)
        englishVoiceRecorder = root.findViewById<VoiceRecorderView>(R.id.english_voice_recorder).also(::wireRecorder)
        keyboardLayer = root.findViewById(R.id.keyboard_layer)
        emojiSearchTop = root.findViewById(R.id.emoji_search_top)
        root.findViewById<ChevronBackView>(R.id.emoji_search_back).onTap = { emojiEvent(EmojiPanelEvent.Back) }
        emojiSearchQuery = root.findViewById(R.id.emoji_search_query)
        emojiSearchBar = root.findViewById<EmojiSearchFieldView>(R.id.emoji_search_bar).also { bar ->
            bar.onTap = { emojiEvent(EmojiPanelEvent.SearchBar) }
        }
        keyPreviewPopup?.hideImmediately()
        keyPreviewPopup = KeyPreviewPopup(keyboardContext)
        systemBottomSpacer = root.findViewById(R.id.system_bottom_spacer)
        // Last child of the root, so the card and the notice draw over the rows and keys.
        forgetCard = ForgetCardView(keyboardContext).also { card ->
            card.onForget = { forgetFlow.confirm() }
            card.onDismiss = { forgetFlow.dismiss() }
            card.onUndo = { forgetFlow.undo() }
            (root as FrameLayout).addView(card, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        applySystemBottomSpacing(root)
        // The initial empty render can arrive from focusIn before this hierarchy
        // exists. Render the complete current state now that every view is attached,
        // otherwise the idle Khmer tray stays invisible until the first keypress.
        renderKeyboardState(handler?.keyboardState ?: KeyboardState.Qwerty)
        return root
    }

    // The light/dark choice may have changed in Settings since the view was built; the
    // framework keeps the input view across openings, so rebuild it when the mode differs.
    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        if (resolveKeyboardDark() != keyboardDark) setInputView(onCreateInputView())
        syncPersonalWords()
    }

    // Hand the shared session the saved words when the file changed since this service last
    // looked (first look included; the app's saved-words list may have edited it). Waits for a
    // handler so a first look is never spent before the session is ready.
    private fun syncPersonalWords() {
        val h = handler ?: return
        val words = try {
            personalWords.loadIfChanged()
        } catch (_: java.io.IOException) {
            null
        } ?: return
        h.setPersonalWords(PersonalWordsStore.serialize(words))
    }

    // Write the learned words (off the main thread) when they changed since the last write.
    private fun saveLearnedWords() {
        val s = sharedSession ?: return
        learnedWords.save(s)
    }

    // Keeps the latest row for the candidate row. A row follows each commit, accepted word and
    // caret move, so the learned words are written here too.
    private fun storeNextWordRow(row: NextWordRow) {
        nextWordRow = row
        forgetFlow.rowChanged()
        saveLearnedWords()
        redrawIdleKhmerTray()
    }

    // The idle Khmer tray shows the row's words, so a new row redraws it. English, Suggest
    // Character and spell mode keep what they show.
    private fun redrawIdleKhmerTray() {
        if (!showingIdleKhmerTray || spelling != null || emojiMode != EmojiPanelMode.Closed) return
        val presentation = KhmerInputChrome.presentation(handler?.keyboardState, "", KhmerRenderState())
        if (presentation == KhmerInputChromePresentation.QuickAccess) renderIdleKhmerTray()
    }

    // Long-press on a learned word in the candidate row: the Forget card opens under it.
    private fun onNextWordLongPress(item: NextWordItem, anchor: View) {
        val row = candidateScroll ?: return
        forgetCard?.attachTo(anchor, row)
        forgetFlow.longPress(item)
    }

    // Long-press on a ★ chip while composing: the Forget card for the saved word `roman` → `khmer`.
    private fun onSavedChipLongPress(chip: View, roman: String, khmer: String) {
        val row = candidateScroll ?: return
        forgetCard?.attachTo(chip, row)
        forgetFlow.longPressSaved(roman, khmer)
    }

    // Forget on the card. A learned pair leaves the session (the row redraws and the learned words
    // are written with it); a saved word leaves personal_words.tsv and the session takes the new
    // list, so its ★ chip goes. `done` gets Undo, or null when nothing was forgotten.
    private fun forget(target: ForgetTarget, done: (undo: (() -> Unit)?) -> Unit) {
        when (target) {
            is ForgetTarget.Learned -> {
                val h = handler
                if (h == null) done(null) else h.forgetLearned(target.word, done)
            }
            is ForgetTarget.Saved -> done(forgetSaved(target.roman, target.word))
        }
    }

    private fun forgetSaved(roman: String, khmer: String): (() -> Unit)? {
        val removed = try {
            personalWords.forget(roman, khmer)
        } catch (_: java.io.IOException) {
            return null
        }
        if (removed.isEmpty()) return null
        sendPersonalWords()
        return {
            try {
                personalWords.restore(removed)
                sendPersonalWords()
            } catch (_: java.io.IOException) {
                // The word stays forgotten.
            }
        }
    }

    // Hands the session the saved words as the file holds them now.
    private fun sendPersonalWords() {
        val h = handler ?: return
        val tsv = try {
            personalWords.tsv()
        } catch (_: java.io.IOException) {
            return
        }
        h.setPersonalWords(tsv)
    }

    private fun showForgetUi(ui: ForgetUi) {
        val card = forgetCard ?: return
        when (ui) {
            ForgetUi.Hidden -> card.hide()
            is ForgetUi.Card -> card.showCard(getString(R.string.forget_action))
            is ForgetUi.Notice -> card.showNotice(
                getString(R.string.forgotten_notice, ui.word),
                getString(R.string.saved_words_undo),
            )
        }
    }

    private fun resolveKeyboardDark(): Boolean = KeyboardAppearancePreference.get(this).isDark(systemDark())

    private fun systemDark(): Boolean =
        (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

    override fun onFinishInputView(finishingInput: Boolean) {
        voice?.abandon()
        forgetFlow.reset()
        leaveSpellMode()
        emojiEvent(EmojiPanelEvent.InputRestarted)
        keyPreviewPopup?.hideImmediately()
        super.onFinishInputView(finishingInput)
    }

    private fun applyWindowBlur() {
        val win = window?.window ?: return
        win.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        if (Build.VERSION.SDK_INT >= 31) {
            val radiusPx = (20 * resources.displayMetrics.density).toInt()
            win.setBackgroundBlurRadius(radiusPx)
        }
    }

    // The bottom spacer height the current keyboard view last had, null before the first view. A
    // rebuilt view starts at it, so it is laid out at its final height before its own insets arrive.
    private var lastSpacerHeight: Int? = null

    private fun applySystemBottomSpacing(root: View) {
        val fallbackBottom = 12.dp()
        // Seed the spacer with the REAL bottom inset before first paint so the
        // keyboard doesn't render short and then jump up when the async inset
        // listener fires a frame later. Prefer the already-attached window insets;
        // fall back to the system navigation-bar height; then a small default.
        val initialBottom = BottomInsetSpec.spacerHeight(fallbackBottom, currentBottomInset(root), lastSpacerHeight)
        setSystemBottomSpacerHeight(initialBottom)
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bottomInset = insets
                .getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
                .bottom
            setSystemBottomSpacerHeight(maxOf(fallbackBottom, bottomInset))
            insets
        }
        ViewCompat.requestApplyInsets(root)
    }

    // Best available bottom inset at layout time, before the async listener fires.
    private fun currentBottomInset(root: View): Int {
        ViewCompat.getRootWindowInsets(root)?.let { insets ->
            val b = insets
                .getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
                .bottom
            if (b > 0) return b
        }
        // Not attached yet: use the system navigation-bar height so the first
        // frame is already the right size (the common cause of the open-jump).
        @Suppress("DiscouragedApi", "InternalInsetResource")
        val id = resources.getIdentifier("navigation_bar_height", "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else 0
    }

    private fun setSystemBottomSpacerHeight(height: Int) {
        lastSpacerHeight = height
        val spacer = systemBottomSpacer ?: return
        val params = spacer.layoutParams
        if (params.height != height) {
            params.height = height
            spacer.layoutParams = params
        }
    }

    // ── Key wiring ─────────────────────────────────────────────────────────────

    private fun renderKeyboardLayer(layer: KeyboardLayer) {
        currentLayer = layer
        val container = keyboardLayer ?: return
        container.removeAllViews()

        val state = handler?.keyboardState ?: KeyboardState.Qwerty
        val shift = handler?.shiftState ?: ShiftState.Off
        val factory: KeyViewFactory = GlassKeyViewFactory(state, shift)

        val rows = KeyboardLayerSpec.rows(layer, KeyboardPresentationSpec.layoutShift(state, shift))
        rows.forEachIndexed { rowIndex, keys ->
            val row = LinearLayout(keyboardContext).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    0,
                    1f,
                )
            }
            addGridRow(row, keys, factory, isQwertyLetterRow(layer, rowIndex, keys))
            container.addView(row)
        }
        shownKeys = ShownKeys(state, shift)
    }

    // The input view is kept from field to field, so its keys may still show the previous
    // handler's state (En lit, Shift on).
    private fun redrawKeysAfterFocus() {
        val h = handler ?: return
        when (KeyboardPresentationSpec.redrawAfterFocus(shownKeys, h.keyboardState, h.shiftState)) {
            KeyRedraw.None -> Unit
            KeyRedraw.Relabel -> relabelKeyboardLayer()
            KeyRedraw.State -> renderKeyboardState(h.keyboardState)
        }
    }

    // English Shift changed: update keycaps in place rather than rebuilding, so a
    // second finger already down (fast typing) is not cut off mid-tap.
    private fun relabelKeyboardLayer() {
        if (keyboardLayer == null || emojiMode == EmojiPanelMode.Panel) return
        val state = handler?.keyboardState ?: KeyboardState.Qwerty
        val shift = handler?.shiftState ?: ShiftState.Off
        val pairs = keyViews(KeyboardLayerSpec.rows(currentLayer, KeyboardPresentationSpec.layoutShift(state, shift)))
        if (pairs == null) {
            renderKeyboardLayer(currentLayer)
            return
        }
        pairs.forEach { (view, key) ->
            view.relabel(key, KeyboardPresentationSpec.isKeyActive(key, state, shift))
        }
        shownKeys = ShownKeys(state, shift)
    }

    // The shown layer's key views paired with the keys they draw; null when they no longer match.
    private fun keyViews(rows: List<List<KeyboardKey>>): List<Pair<GlassKeyView, KeyboardKey>>? {
        val container = keyboardLayer ?: return null
        val keys = rows.flatten()
        val views = (0 until container.childCount)
            .mapNotNull { container.getChildAt(it) as? ViewGroup }
            .flatMap { row -> (0 until row.childCount).mapNotNull { row.getChildAt(it) as? GlassKeyView } }
        return if (views.size == keys.size) views.zip(keys) else null
    }

    // En and 123 rest while a word is typed: dimmed, and handleKey ignores their taps.
    private fun restComposingKeys() {
        val shift = KeyboardPresentationSpec.layoutShift(handler?.keyboardState, handler?.shiftState ?: ShiftState.Off)
        keyViews(KeyboardLayerSpec.rows(currentLayer, shift))?.forEach { (view, key) ->
            // Only the keys that can rest: ✦ keeps the resting look applyChrome gave it.
            if (KeyboardPresentationSpec.isKeyResting(key, composing = true)) {
                view.resting = KeyboardPresentationSpec.isKeyResting(key, smartKeyResting)
            }
        }
    }

    // Rows 2 (asdfghjkl) and 3 (✦ + zxcvbnm + ⌫) of the QWERTY layer get iOS-parity
    // geometry: letter keys keep the row-1 width (weight 1); row 2 is centered with
    // side-inset spacers; row 3's edge controls widen to fill. Every other row keeps
    // the plain weighted fill.
    private fun isQwertyLetterRow(layer: KeyboardLayer, rowIndex: Int, keys: List<KeyboardKey>): Boolean =
        layer == KeyboardLayer.Qwerty && (rowIndex == 1 || rowIndex == 2)

    private fun addGridRow(
        row: LinearLayout,
        keys: List<KeyboardKey>,
        factory: KeyViewFactory,
        gridRow: Boolean,
    ) {
        // iOS QwertyCharacterGridLayout is pure ratios of the letter-key width, so a
        // representative width makes the spacer/control weights exact without a measure pass.
        val grid = QwertyCharacterGridLayout(availableWidth = REFERENCE_ROW_WIDTH, spacing = KEY_GAP_PX)
        val letterCount = keys.count { it.action == KeyboardKeyAction.Insert }

        if (gridRow && letterCount == 9) {
            // Row 2: center 9 constant-width letters with an inset spacer each side.
            // The side margins hand their taps to A and L (no dead zone).
            val insetWeight = grid.row2SideInset / grid.characterKeyWidth
            val keyViews = keys.map { gridKeyView(factory, it, 1f) }
            rowTwoFirstKey = keyViews.first()
            row.addView(forwardingSpacer(insetWeight) { keyViews.first() })
            keyViews.forEach { row.addView(it) }
            row.addView(forwardingSpacer(insetWeight) { keyViews.last() })
            return
        }
        if (gridRow && letterCount == 7) {
            // Row 3: wide edge controls around 7 constant-width letters.
            val controlWeight = grid.row3ControlWidth / grid.characterKeyWidth
            val keyViews = keys.map { key ->
                val weight = if (key.action == KeyboardKeyAction.Insert) 1f else controlWeight
                gridKeyView(factory, key, weight)
            }
            keyViews.forEach { row.addView(it) }
            rowThreeFirstLetterKey = keys.indexOfFirst { it.action == KeyboardKeyAction.Insert }
                .takeIf { it >= 0 }?.let { keyViews[it] }
            val smartIndex = keys.indexOfFirst { it.action == KeyboardKeyAction.TogglePanel }
            (keyViews.getOrNull(smartIndex) as? GlassKeyView)?.let { attachSmartKeyRouting(it) }
            return
        }
        // Every other row: plain weighted fill.
        keys.forEach { row.addView(gridKeyView(factory, it, KeyViewStyle.weightFor(it))) }
    }

    // While a word is typed the ✦ key hands its touches to A (top half) or Z (bottom half);
    // otherwise it answers as it always did.
    private fun attachSmartKeyRouting(smart: GlassKeyView) {
        smartKeyView = smart
        smart.resting = smartKeyResting
        smart.setOnTouchListener(
            TouchRegionForwarder { host, x, y ->
                val target = SmartKeyTouchRule.target(
                    composing = smartKeyResting,
                    state = handler?.keyboardState,
                    x = x, y = y,
                    width = host.width.toFloat(), height = host.height.toFloat(),
                )
                when (target) {
                    SmartKeyTarget.SmartKey -> null
                    is SmartKeyTarget.Letter -> if (target.input == "a") rowTwoFirstKey else rowThreeFirstLetterKey
                }
            },
        )
    }

    private fun gridKeyView(factory: KeyViewFactory, key: KeyboardKey, weight: Float): View {
        val view = factory.makeKeyView(keyboardContext, key) { handleKey(key) }
        if (view is GlassKeyView) view.resting = KeyboardPresentationSpec.isKeyResting(key, smartKeyResting)
        if (view is BackspaceKeyView) {
            view.onHoldFire = { voiceFirst { handler?.backspaceHoldFired() } }
            view.onHoldEnd = { voiceFirst { handler?.backspaceHoldEnded() } }
        }
        // Long-press a hinted letter key inserts its hint (a digit or a Khmer mark), committing any word in progress first.
        if (view is GlassKeyView && key.action == KeyboardKeyAction.Insert) {
            view.onHintLongPress = { hint -> voiceFirst { handler?.sendLiteralKeycap(hint) } }
        }
        // Sliding on the space bar moves the cursor. With TalkBack on, space stays tap-only.
        if (view is GlassKeyView && key.action == KeyboardKeyAction.Space &&
            getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled != true
        ) {
            view.onSlideStep = { step ->
                if (voiceActive) {
                    voiceFirst { handler?.moveCursor(step) }
                    true
                } else {
                    handler?.moveCursor(step) ?: false
                }
            }
        }
        // Keypress preview bubble on letter keys only (iOS parity — no bubble over
        // space/backspace/return/toggles).
        if ((key.action == KeyboardKeyAction.Insert || key.action == KeyboardKeyAction.InsertLiteral) &&
            view is GlassKeyView
        ) {
            view.onPreviewShow = {
                handler?.keyTouchBegan()
                keyPreviewPopup?.show(it, it.previewLabel)
            }
            view.onPreviewHide = { keyPreviewPopup?.hide(view) }
        }
        view.layoutParams = LinearLayout.LayoutParams(
            0,
            LinearLayout.LayoutParams.MATCH_PARENT,
            weight,
        )
        return view
    }

    private fun forwardingSpacer(weight: Float, key: () -> View): View =
        TouchForwardingSpacer(keyboardContext, key).apply {
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, weight)
        }

    private fun handleKey(key: KeyboardKey) {
        val v = voice
        if (v == null || !v.isActive) return pressKey(key)
        when (key.action) {
            // These only change what the keys show.
            KeyboardKeyAction.SwitchToQwerty,
            KeyboardKeyAction.SwitchToNumeric,
            KeyboardKeyAction.SwitchToSymbols,
            KeyboardKeyAction.Shift -> pressKey(key)
            // The emoji panel and Suggest Character need the rows the recorder uses.
            KeyboardKeyAction.Emoji,
            KeyboardKeyAction.TogglePanel -> v.stopThen { pressKey(key) }
            else -> v.beforeKey {
                pressKey(key)
                // English letters go straight into the field, so voice waits for the word to end.
                if (key.action == KeyboardKeyAction.Insert && handler?.keyboardState == KeyboardState.English) {
                    v.holdOff(ENGLISH_TYPING_PAUSE_MS)
                }
            }
        }
    }

    // Words said before a key land before it.
    private fun voiceFirst(key: () -> Unit) {
        voice?.beforeKey(key) ?: key()
    }

    private fun pressKey(key: KeyboardKey) {
        // A key press ends the Undo notice; the row goes back to what the keys make of it.
        forgetFlow.reset()
        when (key.action) {
            KeyboardKeyAction.Insert -> handler?.sendChar(key.input)
            KeyboardKeyAction.InsertLiteral -> handler?.sendLiteralKeycap(key.input)
            KeyboardKeyAction.Backspace -> handler?.sendBackspace()
            KeyboardKeyAction.Space -> handler?.sendSpace()
            KeyboardKeyAction.Return -> handler?.sendReturn()
            // The panel's ABC closes the panel; elsewhere ABC leaves the 123 / #+= layer.
            KeyboardKeyAction.SwitchToQwerty ->
                if (emojiMode == EmojiPanelMode.Panel) emojiEvent(EmojiPanelEvent.Abc) else renderKeyboardLayer(KeyboardLayer.Qwerty)
            KeyboardKeyAction.SwitchToNumeric ->
                if (!KeyboardPresentationSpec.isKeyResting(key, smartKeyResting)) renderKeyboardLayer(KeyboardLayer.Numeric)
            KeyboardKeyAction.SwitchToSymbols -> renderKeyboardLayer(KeyboardLayer.Symbols)
            // Suggest Character has no place in the emoji search: ✦ rests there.
            KeyboardKeyAction.TogglePanel -> if (emojiMode == EmojiPanelMode.Closed) handler?.toggleSuggestCharacter()
            KeyboardKeyAction.Shift -> handler?.tapShift(SystemClock.uptimeMillis())
            KeyboardKeyAction.ToggleEnglish ->
                if (!KeyboardPresentationSpec.isKeyResting(key, smartKeyResting)) handler?.toggleEnglish()
            KeyboardKeyAction.NextKeyboard -> switchToNextKeyboard()
            KeyboardKeyAction.Emoji ->
                if (!KeyboardPresentationSpec.isKeyResting(key, smartKeyResting)) openEmojiFromKey()
        }
    }

    // Advance to the next input method (ADR-0022). Uses the modern service API on
    // API 28+, falls back to the InputMethodManager token API below that, and to
    // the system picker if no next IME can be advanced to (e.g. we're the only
    // enabled keyboard) — so there is always a way out.
    private fun switchToNextKeyboard() {
        val advanced = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            switchToNextInputMethod(false)
        } else {
            val imm = getSystemService(InputMethodManager::class.java)
            val token = window?.window?.attributes?.token
            @Suppress("DEPRECATION")
            if (token != null) imm?.switchToNextInputMethod(token, false) ?: false else false
        }
        if (!advanced) {
            // No next IME to advance to (e.g. we're the only enabled keyboard) —
            // open the system picker so the user can still add/switch keyboards.
            getSystemService(InputMethodManager::class.java)?.showInputMethodPicker()
        }
    }

    // Long-press on the pill's globe: the system keyboard picker (parity with iOS).
    private fun showKeyboardPicker() {
        getSystemService(InputMethodManager::class.java)?.showInputMethodPicker()
    }

    private fun Int.dp(): Int = (this * resources.displayMetrics.density).toInt()

    private companion object {
        const val ENGLISH_TYPING_PAUSE_MS = 700L
        const val SPOKEN_WORDS_PAUSE_MS = 500L

        // Reference dimensions for QwertyCharacterGridLayout. The layout is pure ratios
        // of the letter-key width, so any representative row width yields exact spacer /
        // edge-control weights; these approximate a typical phone row.
        const val REFERENCE_ROW_WIDTH = 360f
        const val KEY_GAP_PX = 6f

        // keyboard.xml: the key layer and the candidate row heights.
        const val KEY_LAYER_DP = 216
        const val KEY_ROWS = 4
        // The emoji panel's data, from data/emoji (an extra assets dir).
        const val EMOJI_ASSET = "emoji-km.tsv"
        const val CANDIDATE_ROW_DP = 52

        // Process-wide session singleton, built ONCE on a BACKGROUND thread.
        // Two problems this solves:
        //   1. per-instance sessions rebuilt the lexicon (~1.5s) every keyboard
        //      open — the singleton reuses it, and makes set_model_mode's
        //      "skip if already in this mode" guard actually work.
        //   2. even the first build (~4.5s: lexicon + smart refiner) blocked the
        //      main thread. Building it off-thread lets the keyboard open
        //      instantly; onStartInput wires the handler once the session lands.
        @Volatile private var sharedSession: KhmerImeSession? = null

        // The one queue for the shared session's work. Every handler gets it, so an old field's
        // queued reset runs before the next field's focus and keys.
        private val sessionDispatcher: KhmerDispatcher by lazy { QueuedDispatcher() }

        // One microphone and speech engine for the process; the service instance that listens
        // sets itself as the listener.
        private var sharedMicrophone: MicRecognizer? = null

        // English or Khmer, for every handler: English stays on until EN is pressed again or the
        // process ends.
        private val languageMode = LanguageMode()

        // The one thread for the learned-words file, so its reads and writes stay in order and
        // the flash sync never runs on the main thread.
        private val learnedWordsIo: java.util.concurrent.Executor by lazy {
            java.util.concurrent.Executors.newSingleThreadExecutor()
        }
        private val sessionWaiters = java.util.concurrent.CopyOnWriteArrayList<(KhmerImeSession) -> Unit>()

        // Kick the build once, off the main thread. Idempotent.
        @Synchronized
        fun ensureSession(onReady: (KhmerImeSession) -> Unit, main: android.os.Handler) {
            sharedSession?.let { onReady(it); return }
            sessionWaiters.add(onReady)
            if (sessionWaiters.size > 1) return           // build already in flight
            Thread({
                val s = KhmerImeSession()
                sharedSession = s
                main.post {
                    sessionWaiters.forEach { it(s) }
                    sessionWaiters.clear()
                }
            }, "khmer-session-build").apply { isDaemon = true }.start()
        }
    }

    private fun renderKeyboardState(state: KeyboardState) {
        // The emoji panel owns the key area; the search keeps its own rows and follows the layer.
        if (emojiMode == EmojiPanelMode.Panel) return
        if (emojiMode == EmojiPanelMode.Search) {
            renderKeyboardLayer(KeyboardPresentationSpec.keyboardLayerForState(state))
            return
        }
        closeSpelling()
        renderKeyboardLayer(KeyboardPresentationSpec.keyboardLayerForState(state))
        preeditStrip?.clear()
        candidateChipPool.sync(0)
        showingIdleKhmerTray = false
        val presentation = KhmerInputChrome.presentation(
            state, "", KhmerRenderState(), typingEnglishWord = typingEnglishWord,
        )
        applyChrome(presentation)
        when (presentation) {
            KhmerInputChromePresentation.QuickAccess -> renderIdleKhmerTray()
            KhmerInputChromePresentation.EnglishIdle -> showEnglishIdle()
            KhmerInputChromePresentation.CharPickQuickAccess -> renderEmptyCandidateRow()
            else -> Unit
        }
    }

    private fun applyChrome(presentation: KhmerInputChromePresentation) {
        restKeys(presentation)
        hideRecorders()
        preeditStrip?.visibility = when (presentation) {
            KhmerInputChromePresentation.QuickAccess,
            KhmerInputChromePresentation.Composition -> View.VISIBLE
            else -> View.GONE
        }
        candidateScroll?.visibility = when (presentation) {
            KhmerInputChromePresentation.Hidden -> View.GONE
            else -> View.VISIBLE
        }
        if (presentation != KhmerInputChromePresentation.EnglishIdle) englishToolPill?.hide()
    }

    // ✦, En, 123 and ☺ rest while a word is typed.
    private fun restKeys(presentation: KhmerInputChromePresentation) {
        smartKeyResting = SmartKeyTouchRule.rests(presentation)
        smartKeyView?.resting = smartKeyResting
        restComposingKeys()
    }

    private fun resetSuggestCharacterSuggestions() {
        if (emojiMode != EmojiPanelMode.Closed) return
        showingIdleKhmerTray = false
        preeditStrip?.clear()
        candidateChipPool.sync(0)
        applyChrome(KhmerInputChromePresentation.CharPickQuickAccess)
        renderEmptyCandidateRow()
    }

    // ── Render ─────────────────────────────────────────────────────────────────

    // Deferred keystroke pending its decode: the roman is already immediate feedback,
    // so keep both last-decoded suggestion rows visible. Their stale tap targets stay
    // disabled until renderState replaces them with the new composition's choices.
    private fun renderPendingDecode(roman: String) {
        if (spelling != null || emojiMode == EmojiPanelMode.Panel) return
        // The search field keeps the last spelling until the decode lands; the keys follow the typing.
        if (emojiMode == EmojiPanelMode.Search) {
            restKeys(KhmerInputChromePresentation.Composition)
            return
        }
        if (showingIdleKhmerTray) {
            candidateChipPool.sync(0)
            showingIdleKhmerTray = false
        }
        preeditStrip?.showPendingRoman(roman, handler?.romanCursor)
        // Don't shrink the chrome mid-composition. The real decode alternates between
        // StripOnly and StripAndCandidate. Reserve both rows immediately so a decode
        // cannot add the candidate row while another fast tap is still held.
        applyChrome(KhmerInputChromePresentation.Composition)
        setCandidateInteractionEnabled(false)
    }

    private fun renderState(state: KhmerRenderState) {
        if (emojiMode == EmojiPanelMode.Panel) return
        if (emojiMode == EmojiPanelMode.Search) {
            val keyboardState = handler?.keyboardState
            restKeys(
                KhmerInputChrome.presentation(
                    keyboardState, KeyboardPresentationSpec.preeditText(keyboardState, state), state,
                    typingEnglishWord = typingEnglishWord,
                ),
            )
            emojiSearchState = state
            renderEmojiSearch()
            return
        }
        // Spell mode owns the strip and the keys; leaving it redraws the composition. If the
        // composition was cleared under it (the host emptied the field), spell mode closes and
        // the empty state draws.
        if (spelling != null) {
            if (state.preedit.isNotEmpty() || state.segments.isNotEmpty()) return
            closeSpelling()
            restoreKeyboardChrome()
        }
        val keyboardState = handler?.keyboardState
        val romanHint = KeyboardPresentationSpec.preeditText(keyboardState, state)
        val presentation = KhmerInputChrome.presentation(
            keyboardState, romanHint, state, typingEnglishWord = typingEnglishWord,
        )
        applyChrome(presentation)

        if (presentation == KhmerInputChromePresentation.QuickAccess) {
            renderIdleKhmerTray()
            return
        }
        if (presentation == KhmerInputChromePresentation.CharPickQuickAccess) {
            renderEmptyCandidateRow()
            return
        }
        if (presentation == KhmerInputChromePresentation.EnglishIdle) {
            showEnglishIdle()
            return
        }
        // English mode: the row belongs to English suggestions (renderEnglishSuggestions).
        if (presentation == KhmerInputChromePresentation.Hidden ||
            presentation == KhmerInputChromePresentation.EnglishSuggestions
        ) return

        preeditStrip?.render(state, romanHint, handler?.romanCursor)

        if (candidateStrip == null) return
        if (KeyboardPresentationSpec.showsPhraseWheel(keyboardState, state)) {
            // Phrase Wheel: whole-phrase alternatives; a tap selects (previews in strip), a hold
            // commits that phrase at once (a ★ card's hold opens its Forget card instead).
            val alternatives = KeyboardPresentationSpec.phraseAlternatives(state)
            val chips = syncCandidateChips(alternatives.size)
            alternatives.forEachIndexed { chipIndex, alternative ->
                val chip = chips[chipIndex]
                chip.update(
                    text = KeyboardPresentationSpec.candidateDisplayLabel(alternative.text),
                    style = SuggestionStyle.Phrase,
                    // ✦ marks a model-contributed phrase; red when unverified (ADR-0016), as on iOS.
                    fromModel = alternative.fromModel,
                    lexiconVerified = alternative.lexiconVerified,
                    personal = alternative.personal,
                    onLongPress = if (alternative.personal) {
                        { onSavedChipLongPress(chip, KeyboardPresentationSpec.phraseRoman(state, alternative.index), alternative.text) }
                    } else {
                        { handler?.commitPhrase(alternative.index) }
                    },
                    onClick = { handler?.selectPhrase(alternative.index) },
                )
            }
        } else {
            // Word candidates (CharPick / Segment Edit): a tap selects that candidate.
            val selectedIndex = KeyboardPresentationSpec.selectedCandidateIndex(keyboardState, state)
            val candidates = KeyboardPresentationSpec.suggestionCandidates(state)
            val chips = syncCandidateChips(candidates.size)
            candidates.forEachIndexed { index, candidate ->
                val chip = chips[index]
                val personal = KeyboardPresentationSpec.isPersonalCandidate(state, index)
                chip.update(
                    text = KeyboardPresentationSpec.candidateDisplayLabel(candidate),
                    style = SuggestionStyle.forCandidate(index, selectedIndex),
                    personal = personal,
                    onLongPress = if (personal) {
                        { onSavedChipLongPress(chip, KeyboardPresentationSpec.candidateRoman(state), candidate) }
                    } else {
                        null
                    },
                    onClick = { handler?.selectCandidate(index) },
                )
            }
        }
        setCandidateInteractionEnabled(true)
        showingIdleKhmerTray = false
    }

    // English mode word completions, as plain text like the Khmer suggestions.
    // A tap replaces the word being typed and adds a space.
    // Between words the row holds the tool pill instead (showEnglishIdle).
    private fun renderEnglishSuggestions(words: List<String>) {
        if (handler?.keyboardState != KeyboardState.English || spelling != null || emojiMode != EmojiPanelMode.Closed) return
        if (!typingEnglishWord) {
            applyChrome(KhmerInputChromePresentation.EnglishIdle)
            showEnglishIdle()
            return
        }
        applyChrome(KhmerInputChromePresentation.EnglishSuggestions)
        val chips = syncCandidateChips(words.size)
        words.forEachIndexed { index, word ->
            chips[index].update(
                text = word,
                style = SuggestionStyle.Plain,
                onClick = { handler?.selectEnglishSuggestion(word) },
            )
        }
        setCandidateInteractionEnabled(true)
    }

    // English between words: the one row holds the tool pill (globe, look, settings, saved words).
    private fun showEnglishIdle() {
        showingIdleKhmerTray = false
        candidateChipPool.sync(0)
        if (voiceActive) {
            englishToolPill?.hide()
            englishVoiceRecorder?.visibility = View.VISIBLE
            return
        }
        englishVoiceRecorder?.visibility = View.GONE
        englishToolPill?.show(KeyboardAppearancePreference.get(this), ::onIdleTool)
    }

    // Idle Khmer: row 1 holds the tool pill (the recorder while voice typing is on), row 2 the next words (the starter words when none are
    // predicted). Row 2 is empty while the row is not loaded yet; it redraws when the row arrives.
    private fun renderIdleKhmerTray() {
        showingIdleKhmerTray = true
        candidateScroll?.visibility = View.VISIBLE
        if (voiceActive) {
            preeditStrip?.visibility = View.GONE
            voiceRow?.visibility = View.VISIBLE
        } else {
            hideRecorders()
            preeditStrip?.visibility = View.VISIBLE
            preeditStrip?.showIdleTools(KeyboardAppearancePreference.get(this), ::onIdleTool)
        }
        when (val content = SuggestionRowSpec.content(nextWordRow, NextWordPreference.isEnabled(this))) {
            is RowContent.Words -> {
                val chips = syncCandidateChips(content.items.size)
                content.items.forEachIndexed { index, item ->
                    val chip = chips[index]
                    chip.update(
                        text = item.text,
                        style = SuggestionStyle.Plain,
                        onLongPress = if (item.learned) {
                            { onNextWordLongPress(item, chip) }
                        } else {
                            null
                        },
                        onClick = { voiceFirst { handler?.acceptPrediction(item.text) } },
                    )
                }
            }
            RowContent.Empty -> candidateChipPool.sync(0)
        }
        candidateScroll?.scrollTo(0, 0)
        setCandidateInteractionEnabled(true)
    }

    // Row 2 with nothing in it: Suggest Character with no candidates. The row keeps its height.
    private fun renderEmptyCandidateRow() {
        showingIdleKhmerTray = true
        candidateScroll?.visibility = View.VISIBLE
        candidateChipPool.sync(0)
        setCandidateInteractionEnabled(true)
    }

    // Pill tools. The globe switches keyboards; ◐ cycles the look at once; ⚙ and ✎ open the
    // KhmerIME app, since settings are never done inside the keyboard.
    private fun onIdleTool(tool: IdleTool) {
        when (val action = idleToolAction(tool, KeyboardAppearancePreference.get(this))) {
            IdleToolAction.NextKeyboard -> switchToNextKeyboard()
            is IdleToolAction.SetAppearance -> applyAppearance(action.appearance)
            IdleToolAction.OpenSettings, IdleToolAction.OpenSavedWords -> openApp(action)
            IdleToolAction.StartVoice -> startVoice()
        }
    }

    // ── Voice typing ───────────────────────────────────────────────────────────

    private fun wireRecorder(recorder: VoiceRecorderView) {
        recorder.onStop = { voice?.stop() }
        recorder.onCancel = { voice?.cancel() }
    }

    private fun hideRecorders() {
        voiceRow?.visibility = View.GONE
        englishVoiceRecorder?.visibility = View.GONE
    }

    private fun startVoice() {
        val support = VoiceSupport.installed ?: return
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            startActivity(Intent(this, support.permissionScreen).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return
        }
        // The microphone also sits over the emoji panel, which makes way.
        emojiEvent(EmojiPanelEvent.Abc)
        val v = voice ?: makeVoice(support).also { voice = it }
        v.start()
    }

    private fun makeVoice(support: VoiceSupport): VoiceDictation {
        val microphone = sharedMicrophone ?: MicRecognizer(support.engine(applicationContext), mainHandler).also { sharedMicrophone = it }
        val dictation = VoiceDictation(
            recognizer = microphone,
            field = { currentInputConnection?.let(::InputConnectionVoiceField) },
            canWrite = { handler?.isSettled == true },
            now = SystemClock::uptimeMillis,
            onActiveChange = ::showVoice,
        )
        microphone.listener = object : MicRecognizer.Listener {
            override fun onPartial(text: String) = dictation.onPartial(text)
            override fun onSettled(text: String) = dictation.onSettled(text)
            override fun onFailed() = dictation.onFailed()
            override fun onLevel(level: Float) {
                dictation.onLevel(level)
                for (recorder in listOfNotNull(voiceRecorder, englishVoiceRecorder)) {
                    recorder.addBar(dictation.loudness.height)
                    recorder.setElapsed(dictation.elapsedMs)
                }
            }
        }
        return dictation
    }

    // The recorder comes or goes. Music pauses meanwhile, so the microphone hears the person.
    private fun showVoice(active: Boolean) {
        val audio = getSystemService(AudioManager::class.java)
        @Suppress("DEPRECATION")
        if (active) {
            voiceRecorder?.reset()
            englishVoiceRecorder?.reset()
            audio?.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
        } else {
            audio?.abandonAudioFocus(null)
        }
        if (spelling != null || emojiMode != EmojiPanelMode.Closed) return
        when {
            handler?.keyboardState == KeyboardState.English -> {
                applyChrome(KhmerInputChromePresentation.EnglishIdle)
                showEnglishIdle()
            }
            showingIdleKhmerTray -> renderIdleKhmerTray()
        }
        if (!active) handler?.refreshNextWordRow()
    }

    override fun onDestroy() {
        voice?.abandon()
        super.onDestroy()
    }

    // Saves the look and rebuilds the input view in it. The rebuilt view takes the same layout as
    // today's (the same key and candidate row heights) on the same layer (letters, 123 or #+=);
    // the rebuild also clears the Forget flow, and the idle tray is drawn again so the next-word
    // row comes back.
    private fun applyAppearance(appearance: KeyboardAppearance) {
        KeyboardAppearancePreference.set(this, appearance)
        val layer = currentLayer
        // ◐ in the emoji panel's row 1: the panel comes back in the new look.
        val reopenEmoji = emojiMode == EmojiPanelMode.Panel
        setInputView(onCreateInputView())
        renderKeyboardLayer(KeyboardPresentationSpec.layerAfterRebuild(layer, handler?.keyboardState))
        if (handler?.keyboardState == KeyboardState.English) {
            applyChrome(KhmerInputChromePresentation.EnglishIdle)
            showEnglishIdle()
        } else {
            renderIdleKhmerTray()
        }
        if (reopenEmoji) emojiEvent(EmojiPanelEvent.EmojiKey)
    }

    private fun openApp(action: IdleToolAction) {
        when (val plan = appLaunchPlan(action)) {
            is AppLaunchPlan.Fresh ->
                startActivity(Intent(this, plan.screen).addFlags(plan.flags))
            is AppLaunchPlan.WithParentStack ->
                TaskStackBuilder.create(this)
                    .addNextIntentWithParentStack(Intent(this, plan.screen))
                    .startActivities()
            null -> Unit
        }
    }

    // The pooled chips for the candidate row. Each chip is as wide as its text.
    private fun syncCandidateChips(count: Int): List<SuggestionChipView> {
        val chips = candidateChipPool.sync(count)
        chips.forEach { chip -> chip.layoutParams = SuggestionChipView.rowParams(4.dp()) }
        return chips
    }

    // ── Emoji panel ────────────────────────────────────────────────────────────

    // ☺: Suggest Character makes way for the panel (its keys would type into char-pick), then
    // the panel opens, or search goes back to it.
    private fun openEmojiFromKey() {
        val h = handler
        if (emojiMode == EmojiPanelMode.Closed && h?.keyboardState == KeyboardState.SuggestCharacter) {
            h.toggleSuggestCharacter()
        }
        emojiEvent(EmojiPanelEvent.EmojiKey)
    }

    private fun emojiEvent(event: EmojiPanelEvent) {
        val from = emojiMode
        val to = EmojiPanelFlow.next(from, event)
        if (from == to) return
        emojiMode = to
        if (from == EmojiPanelMode.Search) leaveEmojiSearch()
        when (to) {
            EmojiPanelMode.Closed -> closeEmojiPanel()
            EmojiPanelMode.Panel -> showEmojiPanel()
            EmojiPanelMode.Search -> showEmojiSearch()
        }
    }

    // The input view is being rebuilt: its emoji views go with it.
    private fun dropEmojiPanel() {
        if (emojiMode == EmojiPanelMode.Search) emojiSearch?.leave()
        emojiMode = EmojiPanelMode.Closed
        emojiPanel = null
    }

    // Row 1 keeps the idle tools, row 2 is the search bar, the key area holds the grid over
    // ABC · sections · ⌫.
    private fun showEmojiPanel() {
        val layer = keyboardLayer ?: return
        forgetFlow.reset()
        keyPreviewPopup?.hideImmediately()
        showingIdleKhmerTray = false
        smartKeyView = null
        englishToolPill?.hide()
        emojiSearchTop?.visibility = View.GONE
        preeditStrip?.visibility = View.VISIBLE
        preeditStrip?.showIdleTools(KeyboardAppearancePreference.get(this), ::onIdleTool)
        candidateChipPool.sync(0)
        candidateScroll?.visibility = View.GONE
        emojiSearchBar?.apply {
            show("", null)
            visibility = View.VISIBLE
        }

        val panel = EmojiPanelView(keyboardContext, (KEY_LAYER_DP / KEY_ROWS).dp())
        panel.onEmoji = ::typeEmoji
        val factory = GlassKeyViewFactory(handler?.keyboardState ?: KeyboardState.Qwerty, handler?.shiftState ?: ShiftState.Off)
        EmojiPanelSpec.bottomRow().forEach { place ->
            when (place) {
                is EmojiPanelKey.Key -> panel.bottomRow.addView(gridKeyView(factory, place.key, EmojiPanelSpec.weightFor(place)))
                is EmojiPanelKey.Section -> panel.addSectionButton(place.kind, EmojiPanelSpec.weightFor(place))
            }
        }
        layer.removeAllViews()
        layer.addView(panel, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT))
        emojiPanel = panel
        val catalog = emojiCatalog
        if (catalog == null) loadEmojiCatalog() else panel.show(EmojiGrid(catalog.sections()))
    }

    // Row 1 is ‹ and the query, row 2 the matching emoji, the key area the letter keys; the
    // handler types into the search buffer.
    private fun showEmojiSearch() {
        emojiPanel = null
        emojiSearchBar?.visibility = View.GONE
        preeditStrip?.visibility = View.GONE
        emojiSearchTop?.visibility = View.VISIBLE
        candidateScroll?.visibility = View.VISIBLE
        emojiSearchState = null
        emojiSearch?.enter()
        renderKeyboardLayer(KeyboardPresentationSpec.keyboardLayerForState(handler?.keyboardState))
        renderEmojiSearch()
    }

    // Back to the app's field: the word being typed goes into the query first.
    private fun leaveEmojiSearch() {
        emojiSearch?.leave()
        emojiSearchTop?.visibility = View.GONE
        candidateChipPool.sync(0)
    }

    private fun closeEmojiPanel() {
        emojiPanel = null
        emojiSearchBar?.visibility = View.GONE
        emojiSearchTop?.visibility = View.GONE
        renderKeyboardState(handler?.keyboardState ?: KeyboardState.Qwerty)
    }

    // The query or the handler's render changed: redraw the field and its results.
    private fun renderEmojiSearch() {
        if (emojiMode != EmojiPanelMode.Search) return
        val search = emojiSearch ?: return
        val field = search.field(emojiSearchState)
        emojiSearchQuery?.show(field.text, field.caret, field.roman)
        val results = emojiCatalog?.let { search.results(it, emojiSearchState) }.orEmpty()
        val chips = syncCandidateChips(results.size)
        results.forEachIndexed { index, emoji ->
            chips[index].update(text = emoji, style = SuggestionStyle.Emoji, onClick = { typeEmoji(emoji) })
        }
        setCandidateInteractionEnabled(true)
        candidateScroll?.scrollTo(0, 0)
    }

    // An emoji goes into the app. The grid keeps its place.
    private fun typeEmoji(emoji: String) {
        emojiSearch?.typeEmoji(emoji)
    }

    // Reads and filters the catalog off the main thread; the panel or the search shows it when
    // it lands.
    private fun loadEmojiCatalog() {
        if (emojiCatalogLoading) return
        emojiCatalogLoading = true
        val assets = assets
        Thread({
            val catalog = try {
                val text = assets.open(EMOJI_ASSET).bufferedReader().use { it.readText() }
                val paint = Paint()
                EmojiCatalog.parse(text).supported { paint.hasGlyph(it) }
            } catch (_: java.io.IOException) {
                null
            }
            mainHandler.post {
                emojiCatalogLoading = false
                emojiCatalog = catalog ?: return@post
                when (emojiMode) {
                    EmojiPanelMode.Panel -> emojiPanel?.show(EmojiGrid(catalog.sections()))
                    EmojiPanelMode.Search -> renderEmojiSearch()
                    EmojiPanelMode.Closed -> Unit
                }
            }
        }, "emoji-catalog").apply { isDaemon = true }.start()
    }

    // ── Spell mode (personal words) ───────────────────────────────────────────

    // ✎: spell the guess for the segment the person tapped (highlighted, or open in Segment Edit
    // Mode), else for the whole composition. The strip and the key layer swap for the spelling strip and keyboard; the key area
    // grows by the candidate row's height so the keyboard keeps its size.
    private fun openSpellMode() {
        val h = handler ?: return
        if (spelling != null || emojiMode != EmojiPanelMode.Closed) return
        voice?.stop()
        forgetFlow.reset()
        h.spellTarget { target ->
            // Nothing to spell any more: the composition went away, the field changed, or the
            // keyboard hid while the target was on its way.
            if (target == null || handler !== h || spelling != null || !isInputViewShown) return@spellTarget
            val layer = keyboardLayer ?: return@spellTarget
            keyPreviewPopup?.hideImmediately()
            val keys = SpellKeyAreaView(keyboardContext)
            val spell = Spelling(target, KhmerSpellEditor(target.initial), keys)
            spelling = spell
            keys.onTab = { tab -> spellEdit { it.setTab(tab) } }
            keys.onPart = ::selectSpellPart
            keys.onText = { text -> spellEdit { it.press(text) } }
            keys.onCoeng = { spellEdit { it.toggleCoeng() } }
            keys.onBackspace = { spellEdit { it.backspace() } }

            preeditStrip?.visibility = View.GONE
            candidateScroll?.visibility = View.GONE
            spellStrip?.visibility = View.VISIBLE
            layer.removeAllViews()
            setKeyboardLayerHeight(KEY_LAYER_DP + CANDIDATE_ROW_DP)
            layer.addView(keys, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT))
            showSpelling(spell)
        }
    }

    private fun spellEdit(change: (KhmerSpellEditor) -> SpellSnapshot) {
        val spell = spelling ?: return
        spell.snapshot = change(spell.editor)
        spell.notice = null
        showSpelling(spell)
    }

    private fun selectSpellPart(index: Int) {
        spellEdit { editor -> SpellKeyRowSpec.selectPart(editor, index) }
    }

    private fun showSpelling(spell: Spelling) {
        spellStrip?.render(spell.target.roman, spell.snapshot, spell.notice)
        spell.keys.render(spell.snapshot)
    }

    // Save: store roman → Khmer, hand the session the new list, apply the word, leave spell mode.
    // When the file cannot be written the person stays in spell mode and the strip says so
    // (មិនអាចរក្សាទុកបាន), as on iOS.
    private fun saveSpelling() {
        val spell = spelling ?: return
        val khmer = spell.snapshot.text
        if (!spell.snapshot.canSave) return
        val tsv = personalWords.saveForKeyboard(spell.target.roman, khmer)
        if (tsv == null) {
            spell.notice = getString(R.string.saved_words_save_failed)
            showSpelling(spell)
            return
        }
        closeSpelling()
        restoreKeyboardChrome()
        handler?.finishSpell(spell.target, khmer, tsv)
    }

    // ✕ (or the field going away): back to the guess with nothing saved.
    private fun leaveSpellMode() {
        if (spelling == null) return
        closeSpelling()
        restoreKeyboardChrome()
        handler?.rerender()
    }

    private fun closeSpelling() {
        val spell = spelling ?: return
        spelling = null
        spell.editor.close()
        spellStrip?.visibility = View.GONE
        setKeyboardLayerHeight(KEY_LAYER_DP)
    }

    private fun restoreKeyboardChrome() {
        renderKeyboardLayer(currentLayer)
        applyChrome(KhmerInputChromePresentation.Composition)
    }

    private fun setKeyboardLayerHeight(dp: Int) {
        val layer = keyboardLayer ?: return
        val params = layer.layoutParams ?: return
        val height = dp.dp()
        if (params.height != height) {
            params.height = height
            layer.layoutParams = params
        }
    }

    private fun setCandidateInteractionEnabled(enabled: Boolean) {
        val strip = candidateStrip ?: return
        for (index in 0 until strip.childCount) {
            strip.getChildAt(index).isEnabled = enabled
        }
    }
}
