package com.khmerime.layout

data class QuickAccessItem(
    val displayText: String,
    val commitText: String = displayText,
    val accessibilityLabel: String? = null,
)

object QuickAccessSpec {
    val digits: List<QuickAccessItem> =
        "១២៣៤៥៦៧៨៩០".map { QuickAccessItem(it.toString()) }

    // The 16 marks carried as long-press hints on the A..L, Z..N and M keys, in key
    // order. `displayText` is the hint glyph (a combining mark sits on one dotted
    // circle); `commitText` is the bare mark a long-press inserts.
    val keyMarks: List<QuickAccessItem> = listOf(
        keyMark("។", "Khmer full stop"),
        keyMark("៕", "Khmer final period"),
        keyMark("៖", "Khmer sign camnuc pii kuuh"),
        keyMark("ៈ", "Yukaleapintu"),
        keyMark("ៗ", "Khmer repetition sign"),
        keyMark("៘", "Khmer sign beyyal"),
        keyMark("៚", "Khmer sign koomuut"),
        keyMark("៛", "Khmer currency symbol riel"),
        keyMark("៊", "Khmer sign triisap"),
        keyMark("័", "Khmer sign samyok sannya"),
        keyMark("៌", "Khmer sign robat"),
        keyMark("៍", "Khmer sign toandakhiat"),
        keyMark("៏", "Khmer sign ahsda"),
        keyMark("៎", "Khmer sign kakabat"),
        keyMark("៑", "Khmer sign viriam"),
        keyMark("៙", "Khmer sign phnaek muan"),
    )

    private fun keyMark(mark: String, label: String): QuickAccessItem {
        // Only non-spacing marks (Mn) take the dotted circle. ៈ (Mc) is a spacing sign
        // that stands on its own.
        val combining = Character.getType(mark.codePointAt(0)) == Character.NON_SPACING_MARK.toInt()
        return QuickAccessItem(
            displayText = if (combining) "◌$mark" else mark,
            commitText = mark,
            accessibilityLabel = label,
        )
    }
}
