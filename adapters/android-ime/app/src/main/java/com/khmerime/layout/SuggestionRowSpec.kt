package com.khmerime.layout

import com.khmerime.input.NextWordItem
import com.khmerime.input.NextWordRow

// SuggestionRowSpec
// =================
// What the second row of the idle Khmer keyboard shows: the next-word row's words (the starter
// words when no word is predicted), or nothing while the row is not loaded yet or next-word is
// turned off.

sealed interface RowContent {
    object Empty : RowContent

    data class Words(val items: List<NextWordItem>) : RowContent
}

object SuggestionRowSpec {
    const val MAX_ITEMS = 8

    fun content(row: NextWordRow?, nextWordEnabled: Boolean, maxItems: Int = MAX_ITEMS): RowContent {
        if (row == null || !nextWordEnabled || row.items.isEmpty()) return RowContent.Empty
        return RowContent.Words(row.items.take(maxItems))
    }
}
