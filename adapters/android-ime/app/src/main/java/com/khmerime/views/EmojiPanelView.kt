package com.khmerime.views

import android.annotation.SuppressLint
import android.content.Context
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.khmerime.emoji.EmojiGrid
import com.khmerime.emoji.EmojiSectionKind

// EmojiPanelView
// ==============
// The emoji panel in the key area: the emoji grid (8 columns, cells as tall as a key row,
// scrolling through the sections) over the bottom row (ABC · section buttons · ⌫). The service
// fills the bottom row; the current section follows the scroll.
class EmojiPanelView(context: Context, private val cellHeightPx: Int) : LinearLayout(context) {

    private val isDark: Boolean = isKeyboardDark(context, resources.configuration)
    private var grid = EmojiGrid(emptyList())
    private val sectionButtons = mutableListOf<EmojiSectionButtonView>()

    var onEmoji: ((String) -> Unit)? = null

    private val layoutManager = GridLayoutManager(context, EmojiGrid.COLUMNS)
    private val adapter = CellAdapter()
    private val list = RecyclerView(context).apply {
        layoutManager = this@EmojiPanelView.layoutManager
        adapter = this@EmojiPanelView.adapter
        itemAnimator = null
        overScrollMode = View.OVER_SCROLL_NEVER
        isVerticalScrollBarEnabled = false
        addOnScrollListener(object : RecyclerView.OnScrollListener() {
            override fun onScrolled(recyclerView: RecyclerView, dx: Int, dy: Int) = followScroll()
        })
    }

    // ABC, the section buttons and ⌫, added by the service.
    val bottomRow = LinearLayout(context).apply {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER
    }

    init {
        orientation = VERTICAL
        addView(list, LayoutParams(LayoutParams.MATCH_PARENT, 0, GRID_ROWS.toFloat()))
        addView(bottomRow, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
    }

    @SuppressLint("NotifyDataSetChanged")
    fun show(grid: EmojiGrid) {
        this.grid = grid
        adapter.notifyDataSetChanged()
        layoutManager.scrollToPositionWithOffset(0, 0)
        markCurrent(grid.sectionAt(0))
    }

    fun addSectionButton(kind: EmojiSectionKind, weight: Float) {
        val button = EmojiSectionButtonView(context, kind).apply {
            onTap = { scrollTo(kind) }
        }
        sectionButtons.add(button)
        bottomRow.addView(button, LayoutParams(0, LayoutParams.MATCH_PARENT, weight))
        button.current = kind == grid.sectionAt(layoutManager.findFirstVisibleItemPosition().coerceAtLeast(0))
    }

    private fun scrollTo(kind: EmojiSectionKind) {
        val start = grid.startOf(kind) ?: 0
        layoutManager.scrollToPositionWithOffset(start, 0)
        markCurrent(if (grid.startOf(kind) != null) kind else grid.sectionAt(0))
    }

    private fun followScroll() {
        val first = layoutManager.findFirstVisibleItemPosition()
        if (first >= 0) markCurrent(grid.sectionAt(first))
    }

    private fun markCurrent(kind: EmojiSectionKind?) {
        sectionButtons.forEach { it.current = it.kind == kind }
    }

    private inner class CellAdapter : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
        override fun getItemCount(): Int = grid.cells.size

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): RecyclerView.ViewHolder {
            val cell = TextView(parent.context).apply {
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
                setTextColor(GlassColorSpec.keyTextColor(isDark))
                includeFontPadding = false
                layoutParams = RecyclerView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, cellHeightPx)
            }
            return object : RecyclerView.ViewHolder(cell) {}
        }

        override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int) {
            val cell = holder.itemView as TextView
            val emoji = grid.cells[position]
            cell.text = emoji ?: ""
            if (emoji == null) {
                cell.setOnClickListener(null)
                cell.isClickable = false
            } else {
                cell.setOnClickListener {
                    it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onEmoji?.invoke(emoji)
                }
            }
        }
    }

    companion object {
        // The grid shows three rows over the bottom row; the four fill the key area.
        const val GRID_ROWS = 3
    }
}
