package com.khmerime.views

// ForgetCardAttachment
// ====================
// What the Forget card is attached to: the long-pressed word (`anchor`) and the row it sits in
// (`row`). Closing the card releases the word; the row stays, because the Undo notice that follows
// a forget covers it. The next long-press attaches again.

class ForgetCardAttachment<V : Any> {
    var anchor: V? = null
        private set
    var row: V? = null
        private set

    fun attach(anchor: V, row: V) {
        this.anchor = anchor
        this.row = row
    }

    fun closeCard() {
        anchor = null
    }
}
