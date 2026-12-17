package com.khmerime.emoji

// EmojiGrid
// =========
// The panel's sections laid out as grid cells, `columns` to a row. Each section starts on a new
// row; the cells that pad a short last row are null (drawn empty, not tappable).
class EmojiGrid(sections: List<EmojiSection>, val columns: Int = COLUMNS) {

    val cells: List<String?>
    private val starts: List<Pair<EmojiSectionKind, Int>>

    init {
        val cells = ArrayList<String?>()
        val starts = ArrayList<Pair<EmojiSectionKind, Int>>()
        for (section in sections) {
            starts.add(section.kind to cells.size)
            cells.addAll(section.emoji)
            while (cells.size % columns != 0) cells.add(null)
        }
        this.cells = cells
        this.starts = starts
    }

    // The first cell of `kind`, or null when the grid has no such section.
    fun startOf(kind: EmojiSectionKind): Int? = starts.firstOrNull { it.first == kind }?.second

    // The section that `position` falls in.
    fun sectionAt(position: Int): EmojiSectionKind? = starts.lastOrNull { it.second <= position }?.first

    companion object {
        const val COLUMNS = 8
    }
}
