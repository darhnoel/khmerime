package com.khmerime.views

// PendingHintHold
// ===============
// The hinted letter key (A–M, Q–P) whose finger is still down and whose hold has not yet fired.
// Any other key going down supersedes it: the held key types its letter at once, in the order
// the keys were pressed, and its hold never fires. A lone held key still gets its hint.

class PendingHintHold {
    private var owner: Any? = null
    private var onSuperseded: (() -> Unit)? = null

    // Registers `owner` as the pending key. A key that was pending before is superseded first.
    fun hold(owner: Any, onSuperseded: () -> Unit) {
        supersede()
        this.owner = owner
        this.onSuperseded = onSuperseded
    }

    // Another key went down: runs the pending key's action once and clears it.
    fun supersede() {
        val action = onSuperseded
        owner = null
        onSuperseded = null
        action?.invoke()
    }

    // `owner` was released, cancelled or fired its hold. Returns whether it was still pending.
    fun release(owner: Any): Boolean {
        if (this.owner !== owner) return false
        this.owner = null
        onSuperseded = null
        return true
    }
}
