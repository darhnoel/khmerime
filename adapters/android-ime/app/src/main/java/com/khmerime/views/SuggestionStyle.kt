package com.khmerime.views

// How one suggestion reads in the candidate row. Suggestions are plain text on
// the keyboard glass, as on iOS: word candidates 18sp with the selected one
// semibold and the rest in the secondary label color (CandidateRowView), phrase
// alternatives 20sp in the primary color (PhraseWheelView).
enum class SuggestionStyle(val textSizeSp: Float, val bold: Boolean, private val muted: Boolean) {
    Selected(18f, bold = true, muted = false),
    Muted(18f, bold = false, muted = true),
    Plain(18f, bold = false, muted = false),
    Phrase(20f, bold = false, muted = false),
    // Emoji search results: near the emoji grid's size.
    Emoji(26f, bold = false, muted = false);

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

// The glyph drawn before a suggestion. ★ marks a saved personal word (accent orange); ✦ marks a
// model phrase (ADR-0016), red only when it is not lexicon-verified. A personal word shows ★
// even when the model also produced it.
// `color` null = draw in the suggestion's own text color.
class SuggestionMarker private constructor(val glyph: String, val color: Int?) {

    companion object {
        const val PERSONAL_COLOR = 0xFFE8894E.toInt()
        const val UNVERIFIED_COLOR = 0xFFE53935.toInt() // material red 600, reads on light and dark

        private val personal = SuggestionMarker("★ ", PERSONAL_COLOR)
        private val modelUnverified = SuggestionMarker("✦ ", UNVERIFIED_COLOR)
        private val model = SuggestionMarker("✦ ", null)

        fun forChip(personal: Boolean, fromModel: Boolean, lexiconVerified: Boolean): SuggestionMarker? = when {
            personal -> this.personal
            fromModel && !lexiconVerified -> modelUnverified
            fromModel -> model
            else -> null
        }
    }
}
