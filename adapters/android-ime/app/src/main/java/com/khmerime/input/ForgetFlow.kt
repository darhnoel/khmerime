package com.khmerime.input

// ForgetFlow
// ==========
// The Forget card and its Undo notice as pure state. A long-press on a learned word in the
// next-word row, or on a ★ chip while composing, opens the card (⊘ បំភ្លេច). Forget runs
// `forget` and the row shows "បានបំភ្លេច X · មិនធ្វើវិញ" for UNDO_MS; Undo runs what `forget`
// returned. Built-in words open no card. The views draw what `onChange` reports.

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
    // Forgets the target and returns what puts it back; null when nothing was forgotten.
    private val forget: (ForgetTarget) -> (() -> Unit)?,
    private val onChange: (ForgetUi) -> Unit,
) {

    var ui: ForgetUi = ForgetUi.Hidden
        private set

    private var restore: (() -> Unit)? = null
    private var expiry: Cancellable? = null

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

    // ⊘ បំភ្លេច on the card.
    fun confirm() {
        val card = ui as? ForgetUi.Card ?: return
        val undo = forget(card.target)
        if (undo == null) {
            show(ForgetUi.Hidden)
            return
        }
        restore = undo
        show(ForgetUi.Notice(card.target.word))
        expiry = schedule(UNDO_MS) { endNotice() }
    }

    // មិនធ្វើវិញ on the notice.
    fun undo() {
        val undo = restore ?: return
        endNotice()
        undo()
    }

    // Closes the card or ends the notice and its Undo (a key press, the keyboard hiding).
    fun reset() {
        if (ui == ForgetUi.Hidden) return
        endNotice()
    }

    private fun open(target: ForgetTarget) {
        endNotice()
        show(ForgetUi.Card(target))
    }

    private fun endNotice() {
        expiry?.cancel()
        expiry = null
        restore = null
        show(ForgetUi.Hidden)
    }

    private fun show(next: ForgetUi) {
        if (next == ui) return
        ui = next
        onChange(next)
    }
}
