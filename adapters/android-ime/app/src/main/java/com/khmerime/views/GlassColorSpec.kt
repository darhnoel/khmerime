package com.khmerime.views

// Glass look of the keyboard, kept as close as Android allows to the iOS keyboard
// (adapters/ios-keyboard/.../Views/GlassColorSpec.swift + KeyStyle.swift).
//
// Layers, back to front:
//   1. window background blur (Android 12+, KhmerInputMethodService.applyWindowBlur)
//      stands in for the iOS system keyboard backdrop;
//   2. keyboardBackground tints that blur, like the iOS backdrop's material tint;
//   3. each key is a see-through pane (backgroundColor) with a thin rim
//      (borderColor), standing in for the iOS ultra-thin blur material per key.
// Suggestions are plain text on the glass, as on iOS (see SuggestionStyle).
//
// The key and backdrop values are fitted to screenshots of the iOS 27 keyboard
// on an iPhone SE over bright stripes (brightness and how much of the app's color
// shows through, measured behind and inside the keys), not copied from the Swift
// constants: the iOS system backdrop is far more see-through than those suggest.
object GlassColorSpec {
    // Resting key: see-through so the tinted blur reads through it.
    fun backgroundColor(isDark: Boolean): Int =
        if (isDark) argb(132, 54, 53, 51) else argb(165, 236, 237, 238)

    // Tint over the window blur: neutral, light enough that the app's color shows.
    fun keyboardBackground(isDark: Boolean): Int =
        if (isDark) argb(217, 51, 51, 51) else argb(168, 196, 200, 207)

    fun borderColor(isDark: Boolean): Int =
        if (isDark) argb(60, 255, 255, 255) else argb(40, 0, 0, 0)

    fun pressedBackground(isDark: Boolean): Int =
        if (isDark) argb(230, 140, 140, 155) else argb(235, 200, 205, 215)

    // Key preview popup: the pressed fill made solid. iOS blurs under its
    // preview; a PopupWindow cannot, so a translucent fill would show the keys
    // behind through the label.
    fun keyPreviewBackground(isDark: Boolean): Int = pressedBackground(isDark) or (0xFF shl 24)

    fun toggleActiveBackground(isDark: Boolean): Int =
        if (isDark) argb(245, 240, 240, 245) else argb(245, 255, 255, 255)

    fun toggleActiveTextColor(): Int = argb(255, 20, 20, 24)

    // The voice recorder: its rim, sound wave and stop button share one plain grey, and the
    // square on the stop button is its opposite.
    fun voiceAccent(isDark: Boolean): Int =
        if (isDark) argb(255, 240, 240, 245) else argb(255, 28, 28, 30)

    fun voiceStopMark(isDark: Boolean): Int =
        if (isDark) argb(255, 20, 20, 24) else argb(255, 255, 255, 255)

    // iOS .label: pure black / white.
    fun keyTextColor(isDark: Boolean): Int =
        if (isDark) argb(255, 255, 255, 255) else argb(255, 0, 0, 0)

    // Secondary text: the corner hint on a key, muted against keyTextColor.
    fun keyHintTextColor(isDark: Boolean): Int =
        if (isDark) argb(150, 255, 255, 255) else argb(140, 0, 0, 0)

    fun keyHintSizeSp(): Float = 10f

    // iOS: letters 17pt; multi-character labels (123, space, En) 13pt.
    fun keyLabelSizeSp(label: String): Float = if (label.length > 1) 13f else 17f

    // iOS: corner radius is 22% of the height, for keys and the key preview.
    fun keyCornerRadius(heightPx: Float): Float = heightPx * 0.22f

    // iOS KeyPreviewPopupView label: 28pt, medium weight.
    fun keyPreviewLabelSizeSp(): Float = 28f

    fun blurRadiusPx(density: Float): Float = 12f * density

    private fun argb(a: Int, r: Int, g: Int, b: Int): Int =
        (a and 0xFF shl 24) or (r and 0xFF shl 16) or (g and 0xFF shl 8) or (b and 0xFF)
}
