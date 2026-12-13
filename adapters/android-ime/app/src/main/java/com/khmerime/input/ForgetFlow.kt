package com.khmerime.input

// ForgetFlow
// ==========
// The Forget card and its Undo notice as pure state. A long-press on a learned word in the
// next-word row, or on a ★ chip while composing, opens the card (⊘ បំភ្លេច). Forget runs
// `forget`; once it reports what puts the word back, the row shows "បានបំភ្លេច X · មិនធ្វើវិញ" for
// UNDO_MS, and Undo runs that restore once. Built-in words open no card. The views draw what
// `onChange` reports.
//
// The card forgets from the context it opened in, so anything that may move that context closes
// it: a key or a tap elsewhere on the keyboard (`reset`), a new next-word row (`rowChanged`), and
// a field whose text before the caret changed (`textChanged`). `reset` and `textChanged` end the
// notice and its Undo too.

// How long an Undo stays on offer after a delete or a forget (the saved-words list and the
// keyboard's Forget card).
const val UNDO_MS = 4000L

// What the card forgets: a learned pair to `word` from the current context, or a saved personal
// word (`roman` → `word`).
sealed interface ForgetTarget {
    val word: String

    data class Learned(override val word: String) : ForgetTarget
    data class Saved(val roman: String, override val word: String) : ForgetTarget
}

sealed interface ForgetUi {
    data object Hidden : ForgetUi
    data class Card(val target: ForgetTarget) : ForgetUi
    data class Notice(val word: String) : ForgetUi
}

class ForgetFlow(
    // Runs `block` after `delayMs` on the main thread, unless cancelled first.
    private val schedule: (delayMs: Long, block: () -> Unit) -> Cancellable,
    // Forgets the target, then calls `done` on the main thread with what puts it back, or null
    // when nothing was forgotten.
    private val forget: (ForgetTarget, done: ((() -> Unit)?) -> Unit) -> Unit,
    // The text before the caret.
    private val context: () -> String?,
    private val onChange: (ForgetUi) -> Unit,
) {

    var ui: ForgetUi = ForgetUi.Hidden
        private set

    private var restore: (() -> Unit)? = null
    private var expiry: Cancellable? = null

    // The text before the caret when the card opened.
    private var openedContext: String? = null

    // Moves on every open, confirm, Undo and reset. A forget that reports back after it moved
    // shows no notice: the person has moved on.
    private var generation = 0

    // A long-press on a next-word item. A learned word opens the card; true when it did.
    fun longPress(item: NextWordItem): Boolean {
        if (!item.learned) return false
        open(ForgetTarget.Learned(item.text))
        return true
    }

    // A long-press on a ★ chip: the saved word `roman` → `khmer`.
    fun longPressSaved(roman: String, khmer: String) {
        open(ForgetTarget.Saved(roman, khmer))
    }

    // A tap outside the card closes it.
    fun dismiss() {
        if (ui is ForgetUi.Card) show(ForgetUi.Hidden)
    }

    // ⊘ បំភ្លេច on the card. The card closes at once; the notice follows when the forget reports.
    fun confirm() {
        val card = ui as? ForgetUi.Card ?: return
        generation++
        val token = generation
        show(ForgetUi.Hidden)
        forget(card.target) { undo ->
            if (token != generation || undo == null) return@forget
            restore = undo
            show(ForgetUi.Notice(card.target.word))
            expiry = schedule(UNDO_MS) { if (token == generation) reset() }
        }
    }

    // មិនធ្វើវិញ on the notice.
    fun undo() {
        val undo = restore ?: return
        reset()
        undo()
    }

    // Closes the card, or ends the notice and its Undo (a key press, the keyboard hiding).
    fun reset() {
        generation++
        expiry?.cancel()
        expiry = null
        restore = null
        show(ForgetUi.Hidden)
    }

    // A new next-word row landed. An open card closes; the notice stays (the forget's own row
    // lands while it shows).
    fun rowChanged() {
        dismiss()
    }

    // The field changed. Different text before the caret ends the card or the notice.
    fun textChanged() {
        if (ui == ForgetUi.Hidden || context() == openedContext) return
        reset()
    }

    private fun open(target: ForgetTarget) {
        reset()
        openedContext = context()
        show(ForgetUi.Card(target))
    }

    private fun show(next: ForgetUi) {
        if (next == ui) return
        ui = next
        onChange(next)
    }
}
