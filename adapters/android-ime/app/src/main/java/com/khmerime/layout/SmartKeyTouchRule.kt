package com.khmerime.layout

import com.khmerime.input.KeyboardState

// Where a touch on the ✦ key goes.
sealed class SmartKeyTarget {
    object SmartKey : SmartKeyTarget() {
        override fun toString() = "SmartKey"
    }

    data class Letter(val input: String) : SmartKeyTarget()
}

// While a word is typed in Khmer mode the ✦ key rests: it never fires, its top half types A
// and its bottom half types Z. Idle, CharPick (✦ is the way out), English (the key is Shift)
// and the number layers keep every key's touch area as it is.
object SmartKeyTouchRule {
    /** True when the ✦ key shows its resting (dimmed) look: a Composition is active. */
    fun rests(presentation: KhmerInputChromePresentation): Boolean =
        presentation == KhmerInputChromePresentation.Composition

    fun target(
        composing: Boolean,
        state: KeyboardState?,
        x: Float,
        y: Float,
        width: Float,
        height: Float,
    ): SmartKeyTarget {
        if (!composing || state != KeyboardState.Qwerty) return SmartKeyTarget.SmartKey
        return if (y < height / 2f) SmartKeyTarget.Letter("a") else SmartKeyTarget.Letter("z")
    }
}
