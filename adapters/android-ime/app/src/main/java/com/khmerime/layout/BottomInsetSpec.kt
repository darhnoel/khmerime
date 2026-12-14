package com.khmerime.layout

// BottomInsetSpec
// ===============
// The height of the spacer under the keys, which keeps them clear of the system navigation area.
// A view built while the keyboard is on screen is measured at once, but the window insets reach
// it a frame later, and the window does not grow for a spacer that grows after the first layout.
// So a rebuilt view starts at the height the view it replaces last had (`lastApplied`), which
// lives in the same window with the same insets. The first view has none and starts at the best
// inset it can read.

object BottomInsetSpec {
    fun spacerHeight(minimum: Int, current: Int, lastApplied: Int?): Int =
        lastApplied ?: maxOf(minimum, current)
}
