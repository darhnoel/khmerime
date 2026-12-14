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

    // Where to draw a left-aligned glyph so its measured ink sits flush in the box's
    // top-right corner. `inkTop` (negative above the baseline) and `inkRight` are the
    // ink bounds at the unscaled size; `scale` is the factor the paint is drawn at.
    // Returns the draw x and baseline y.
    fun origin(
        inkTop: Float,
        inkRight: Float,
        boxRight: Float,
        boxTop: Float,
        scale: Float,
    ): Pair<Float, Float> =
        (boxRight - inkRight * scale) to (boxTop - inkTop * scale)
}
