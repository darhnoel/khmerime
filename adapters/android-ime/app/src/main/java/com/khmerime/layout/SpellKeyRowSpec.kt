package com.khmerime.layout

import com.khmerime.input.KhmerSpellEditor
import com.khmerime.input.SpellKey

// What the spelling keyboard draws, kept apart from the views so it runs on the JVM.
object SpellKeyRowSpec {

    // Key widths for one row. A key spans `width` columns; a row has 10 columns (8 on the vowel
    // tab), which is the sum of its keys' widths. Widths are cut at the rounded column edges so
    // they always add up to the whole row.
    fun columnWidths(row: List<SpellKey>, totalWidthPx: Int): List<Int> {
        val columns = row.sumOf { it.width }.coerceAtLeast(1)
        var used = 0
        var edge = 0
        return row.map { key ->
            used += key.width
            val next = totalWidthPx * used / columns
            (next - edge).also { edge = next }
        }
    }

    // The keycap text. A vowel sign or mark sits on a dotted circle; while the subscript toggle
    // is on, a consonant shows its subscript form; ឡ has none and stays plain (dimmed).
    fun keyLabel(text: String, coengArmed: Boolean): String = when {
        coengArmed && isConsonant(text) && text != NO_SUBSCRIPT -> "$DOTTED_CIRCLE$COENG$text"
        text.firstOrNull()?.let(::isMark) == true -> "$DOTTED_CIRCLE$text"
        else -> text
    }

    // ឡ has no subscript form: while the toggle is on it is dimmed and does nothing.
    fun isInert(text: String, coengArmed: Boolean): Boolean = coengArmed && text == NO_SUBSCRIPT

    // The tab whose keys replace a selected part: a consonant or subscript opens the consonants,
    // a vowel sign the vowels, and so on. null when no tab has it.
    fun tabForPart(part: String): Int? {
        if (part.firstOrNull() == COENG) return CONSONANT_TAB
        return layouts.indexOfFirst { rows -> rows.any { row -> row.any { it.text == part } } }
            .takeIf { it >= 0 }
    }

    const val CONSONANT_TAB = 0
    const val TAB_COUNT = 3

    private val layouts: List<List<List<SpellKey>>> by lazy {
        (0 until TAB_COUNT).map { KhmerSpellEditor.layout(it) }
    }

    private fun isConsonant(text: String): Boolean = text.length == 1 && text[0] in 'ក'..'អ'

    // Dependent vowels, signs and the coeng: U+17B6–U+17D3 and U+17DD.
    private fun isMark(c: Char): Boolean = c in 'ា'..'៓' || c == '៝'

    private const val COENG = '្'
    private const val DOTTED_CIRCLE = '◌'
    private const val NO_SUBSCRIPT = "ឡ"
}
