package com.khmerime.layout

import com.khmerime.input.NextWordItem
import com.khmerime.input.NextWordKind
import com.khmerime.input.NextWordRow

// SuggestionRowSpec
// =================
// What the first row of the idle Khmer keyboard shows: the next-word row's words, or the
// digits when there is no row, the row is the digits row or has no words, or next-word is
// turned off.

sealed interface RowContent {
    object Digits : RowContent

    data class Words(val items: List<NextWordItem>) : RowContent
}

object SuggestionRowSpec {
    const val MAX_ITEMS = 8

    fun content(row: NextWordRow?, nextWordEnabled: Boolean, maxItems: Int = MAX_ITEMS): RowContent {
        if (row == null || !nextWordEnabled || row.kind == NextWordKind.Digits || row.items.isEmpty()) return RowContent.Digits
        return RowContent.Words(row.items.take(maxItems))
    }
}
