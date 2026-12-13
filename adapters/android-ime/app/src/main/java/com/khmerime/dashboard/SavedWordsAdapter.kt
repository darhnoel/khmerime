package com.khmerime.dashboard

import android.text.Editable
import android.text.SpannableString
import android.text.Spanned
import android.text.TextWatcher
import android.text.style.ForegroundColorSpan
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.TextView
import androidx.core.content.ContextCompat
import androidx.recyclerview.widget.RecyclerView
import com.khmerime.R
import com.khmerime.input.PersonalWord

// SavedWordsAdapter
// =================
// Rows of the saved-words list. A row is a search match (Khmer left, roman muted right, the
// matched part in amber) or, while it is edited, a card with the Khmer and roman fields and
// Delete / Done. A word being added by hand is a blank card at the top (`null` row). The
// activity owns the list and the draft; this adapter only draws them and reports taps.
class SavedWordsAdapter(private val listener: Listener) : RecyclerView.Adapter<SavedWordsAdapter.Holder>() {

    interface Listener {
        fun onRowTapped(word: PersonalWord)
        fun onKhmerFieldTapped(cursor: Int)
        fun onRomanFieldFocused()
        fun onDraftChanged()
        fun onDelete()
        fun onDone()
    }

    // The row being edited: `original` is null for a word added by hand.
    class Draft(val original: PersonalWord?, var roman: String, var khmer: String)

    var draft: Draft? = null
        private set

    // Rows top to bottom; null is the blank row of a word being added.
    private var rows: List<SavedWordsFilter.Match?> = emptyList()

    // The edit card on screen, for the spelling panel to write the Khmer into.
    var editHolder: Holder? = null
        private set

    fun submit(matches: List<SavedWordsFilter.Match>, draft: Draft?) {
        this.draft = draft
        rows = if (draft != null && draft.original == null) listOf(null) + matches else matches
        notifyDataSetChanged()
    }

    fun wordAt(position: Int): PersonalWord? = rows.getOrNull(position)?.word

    fun editPosition(): Int {
        val d = draft ?: return RecyclerView.NO_POSITION
        return if (d.original == null) 0 else rows.indexOfFirst { it?.word == d.original }
    }

    override fun getItemCount(): Int = rows.size

    override fun getItemViewType(position: Int): Int = if (isEditing(rows[position])) EDIT else LINE

    private fun isEditing(row: SavedWordsFilter.Match?): Boolean {
        val d = draft ?: return false
        return if (row == null) d.original == null else row.word == d.original
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder =
        Holder(LayoutInflater.from(parent.context).inflate(R.layout.item_saved_word, parent, false))

    override fun onBindViewHolder(holder: Holder, position: Int) {
        val row = rows[position]
        if (getItemViewType(position) == EDIT) {
            editHolder = holder
            holder.bindEdit(draft!!)
        } else {
            if (editHolder === holder) editHolder = null
            holder.bindLine(row!!, dimmed = draft != null)
        }
    }

    override fun onViewRecycled(holder: Holder) {
        if (editHolder === holder) editHolder = null
    }

    inner class Holder(view: View) : RecyclerView.ViewHolder(view) {
        private val line: View = view.findViewById(R.id.savedWordLine)
        private val khmer: TextView = view.findViewById(R.id.savedWordKhmer)
        private val roman: TextView = view.findViewById(R.id.savedWordRoman)
        private val card: View = view.findViewById(R.id.savedWordCard)
        private val khmerField: EditText = view.findViewById(R.id.savedWordKhmerField)
        private val romanField: EditText = view.findViewById(R.id.savedWordRomanField)
        private val delete: View = view.findViewById(R.id.savedWordDelete)
        private val done: TextView = view.findViewById(R.id.savedWordDone)
        private val amber = ContextCompat.getColor(view.context, R.color.brand_amber)

        // Set while the fields are filled from the draft, so the watchers skip those changes.
        private var filling = false

        init {
            // The Khmer is typed on the in-app spelling keyboard, never the phone's keyboard.
            khmerField.showSoftInputOnFocus = false
            khmerField.setOnClickListener { listener.onKhmerFieldTapped(khmerField.selectionStart) }
            // After the focusing tap has placed the cursor.
            khmerField.setOnFocusChangeListener { _, focused ->
                if (focused) khmerField.post { if (khmerField.hasFocus()) listener.onKhmerFieldTapped(khmerField.selectionStart) }
            }
            romanField.setOnFocusChangeListener { _, focused -> if (focused) listener.onRomanFieldFocused() }
            khmerField.addTextChangedListener(watcher { text -> draft?.khmer = text })
            romanField.addTextChangedListener(watcher { text -> draft?.roman = text })
            romanField.setOnEditorActionListener { _, action, _ ->
                if (action == EditorInfo.IME_ACTION_DONE && draft?.let { canSave(it) } == true) {
                    listener.onDone()
                    true
                } else {
                    false
                }
            }
            delete.setOnClickListener { listener.onDelete() }
            done.setOnClickListener { if (draft?.let { canSave(it) } == true) listener.onDone() }
        }

        fun bindLine(match: SavedWordsFilter.Match, dimmed: Boolean) {
            line.visibility = View.VISIBLE
            card.visibility = View.GONE
            khmer.text = highlight(match.word.khmer, match.khmerRange)
            roman.text = highlight(match.word.roman, match.romanRange)
            line.alpha = if (dimmed) DIMMED else 1f
            line.setOnClickListener { listener.onRowTapped(match.word) }
        }

        fun bindEdit(d: Draft) {
            line.visibility = View.GONE
            card.visibility = View.VISIBLE
            filling = true
            if (khmerField.text.toString() != d.khmer) khmerField.setText(d.khmer)
            if (romanField.text.toString() != d.roman) romanField.setText(d.roman)
            filling = false
            refreshDone(d)
        }

        // The spelling panel's text and cursor, shown in the Khmer field.
        fun showKhmer(text: String, cursor: Int) {
            filling = true
            if (khmerField.text.toString() != text) khmerField.setText(text)
            filling = false
            draft?.khmer = text
            if (khmerField.hasFocus()) khmerField.setSelection(cursor.coerceIn(0, text.length))
            draft?.let(::refreshDone)
        }

        // Opens the Khmer with the cursor after the last letter.
        fun focusKhmer() {
            khmerField.setSelection(khmerField.text.length)
            khmerField.requestFocus()
        }

        fun focusRoman() {
            romanField.requestFocus()
            romanField.setSelection(romanField.text.length)
        }

        private fun refreshDone(d: Draft) {
            val enabled = canSave(d)
            done.isEnabled = enabled
            done.alpha = if (enabled) 1f else DIMMED
        }

        private fun canSave(d: Draft) = SavedWordsFilter.canSave(d.roman, d.khmer)

        private fun watcher(store: (String) -> Unit) = object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
            override fun afterTextChanged(s: Editable?) {
                if (filling) return
                store(s?.toString().orEmpty())
                draft?.let(::refreshDone)
                listener.onDraftChanged()
            }
        }

        private fun highlight(text: String, range: IntRange?): CharSequence {
            if (range == null) return text
            return SpannableString(text).apply {
                setSpan(ForegroundColorSpan(amber), range.first, range.last + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
    }

    private companion object {
        const val LINE = 0
        const val EDIT = 1
        const val DIMMED = 0.35f
    }
}
