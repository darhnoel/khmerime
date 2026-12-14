package com.khmerime.layout

// Sizing for the small hint glyph in a key's top-right corner: it keeps the standard
// hint size when it fits its box and shrinks proportionally until it does.
object HintFit {
    // Scale factor (at most 1) that fits a glyph of the given size inside the box.
    fun scale(glyphWidth: Float, glyphHeight: Float, boxWidth: Float, boxHeight: Float): Float {
        if (glyphWidth <= 0f || glyphHeight <= 0f) return 1f
        return minOf(1f, boxWidth / glyphWidth, boxHeight / glyphHeight)
    }

    // The hint's box: half the key's width and a third of its height.
    fun box(keyWidth: Float, keyHeight: Float): Pair<Float, Float> =
        keyWidth * 0.5f to keyHeight / 3f
}
