package com.khmerime.views

// How one suggestion reads in the candidate row. Suggestions are plain text on
// the keyboard glass, as on iOS: word candidates 18sp with the selected one
// semibold and the rest in the secondary label color (CandidateRowView), phrase
// alternatives 20sp in the primary color (PhraseWheelView).
enum class SuggestionStyle(val textSizeSp: Float, val bold: Boolean, private val muted: Boolean) {
    Selected(18f, bold = true, muted = false),
    Muted(18f, bold = false, muted = true),
    Plain(18f, bold = false, muted = false),
    Phrase(20f, bold = false, muted = false);

    fun textColor(isDark: Boolean): Int = when {
        muted && isDark -> 0x99EBEBF5.toInt()
        muted -> 0x993C3C43.toInt()
        else -> GlassColorSpec.keyTextColor(isDark)
    }

    companion object {
        fun forCandidate(index: Int, selectedIndex: Int?): SuggestionStyle = when (selectedIndex) {
            null -> Plain
            index -> Selected
            else -> Muted
        }
    }
}
