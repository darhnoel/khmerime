package com.khmerime.layout

// BottomInsetSpec
// ===============
// The height of the spacer under the keys, which keeps them clear of the system navigation area.
// A view built while the keyboard is on screen is measured at once, but the window insets reach
// it a frame later, and the window does not grow for a spacer that grows after the first layout.
// So the spacer starts at the largest bottom inset seen so far (`remembered`), and a rebuilt view
// has the same height as the one it replaces.

object BottomInsetSpec {
    fun spacerHeight(minimum: Int, current: Int, remembered: Int): Int =
        maxOf(minimum, current, remembered)
}
