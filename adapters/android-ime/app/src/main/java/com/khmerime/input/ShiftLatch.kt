package com.khmerime.input

// English-mode Shift. Same rules as the stock iOS and Gboard keyboards:
//   tap            → Once   (next letter uppercase, then back to Off)
//   quick 2nd tap  → Locked (caps lock until tapped again)
//   tap while on   → Off
// Time is passed in so the rules stay testable without a clock.

enum class ShiftState { Off, Once, Locked }

class ShiftLatch {
    var state: ShiftState = ShiftState.Off
        private set

    // Time of the tap that turned Shift on; a second tap within DOUBLE_TAP_MS locks.
    private var onSinceMs: Long? = null

    fun tap(nowMs: Long) {
        state = when (state) {
            ShiftState.Off -> {
                onSinceMs = nowMs
                ShiftState.Once
            }
            ShiftState.Once -> {
                val since = onSinceMs
                onSinceMs = null
                if (since != null && nowMs - since <= DOUBLE_TAP_MS) ShiftState.Locked else ShiftState.Off
            }
            ShiftState.Locked -> {
                onSinceMs = null
                ShiftState.Off
            }
        }
    }

    fun letterTyped() {
        if (state == ShiftState.Once) reset()
    }

    fun reset() {
        state = ShiftState.Off
        onSinceMs = null
    }

    fun apply(letter: String): String =
        if (state == ShiftState.Off) letter else letter.uppercase()

    companion object {
        const val DOUBLE_TAP_MS = 350L
    }
}
