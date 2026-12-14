package com.khmerime.dashboard

import android.content.ClipData
import android.content.Intent
import android.graphics.Canvas
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.PopupMenu
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.appcompat.view.ContextThemeWrapper
import androidx.core.content.FileProvider
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.recyclerview.widget.ItemTouchHelper
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.khmerime.R
import com.khmerime.input.KhmerSpellEditor
import com.khmerime.input.PersonalWord
import com.khmerime.input.PersonalWordsStore
import com.khmerime.input.SpellSnapshot
import com.khmerime.input.UNDO_MS
import com.khmerime.layout.SpellKeyRowSpec
import com.khmerime.views.GlassColorSpec
import com.khmerime.views.SpellKeyAreaView
import com.khmerime.views.SpellStripView
import com.khmerime.views.keyboardContext
import java.io.File
import java.io.IOException

// SavedWordsActivity
// ==================
// The saved personal words, from Settings › ពាក្យរក្សាទុក. One line per word, newest first.
// + adds a blank row at the top; tapping a row edits it in place (the Khmer with the spelling
// keyboard as an in-app panel, the roman with the phone's keyboard); swipe left or the edit
// card's លុប asks «លុបពាក្យនេះ?» with the word, and only លុប there deletes; from 30 words a
// search field and a scroll thumb show; ⋯ › Export shares the file. Every change is written to
// personal_words.tsv at once (PersonalWordsStore, in the files dir); the keyboard picks it up
// the next time it opens. A write that fails leaves the screen as it was and shows
// មិនអាចរក្សាទុកបាន.
class SavedWordsActivity : AppCompatActivity(), SavedWordsAdapter.Listener {

    private lateinit var store: PersonalWordsStore
    private lateinit var adapter: SavedWordsAdapter
    private lateinit var list: RecyclerView
    private lateinit var thumb: ScrollThumbView
    private lateinit var searchBox: View
    private lateinit var search: EditText
    private lateinit var count: TextView
    private lateinit var empty: View
    private lateinit var more: View
    private lateinit var spellPanel: LinearLayout

    // The saved words, oldest first (file order).
    private var words: List<PersonalWord> = emptyList()
    private var draft: SavedWordsAdapter.Draft? = null

    // The delete confirm box while it is open.
    private var confirm: AlertDialog? = null

    // The spelling panel while it is open; `before` is the Khmer it opened on, for ✕.
    private var spelling: Spelling? = null

    private class Spelling(
        val editor: KhmerSpellEditor,
        val strip: SpellStripView,
        val keys: SpellKeyAreaView,
        val before: String,
    ) {
        var snapshot: SpellSnapshot = editor.snapshot()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_saved_words)
        store = PersonalWordsStore(filesDir)

        // Edge to edge on every Android version, so the bars and the phone's keyboard arrive as
        // insets (padding below) the same way everywhere.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val root = findViewById<View>(R.id.savedWordsRoot)
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            v.setPadding(bars.left, bars.top, bars.right, maxOf(bars.bottom, ime.bottom))
            insets
        }

        list = findViewById(R.id.savedWordsList)
        thumb = findViewById(R.id.savedWordsThumb)
        searchBox = findViewById(R.id.savedWordsSearchBox)
        search = findViewById(R.id.savedWordsSearch)
        count = findViewById(R.id.savedWordsCount)
        empty = findViewById(R.id.savedWordsEmpty)
        more = findViewById(R.id.savedWordsMore)
        spellPanel = findViewById(R.id.savedWordsSpellPanel)

        adapter = SavedWordsAdapter(this)
        list.layoutManager = LinearLayoutManager(this)
        list.adapter = adapter
        list.itemAnimator = null
        thumb.attach(list)
        ItemTouchHelper(SwipeToDelete()).attachToRecyclerView(list)

        findViewById<View>(R.id.savedWordsBack).setOnClickListener { onBackPressedDispatcher.onBackPressed() }
        findViewById<View>(R.id.savedWordsAdd).setOnClickListener { startNewWord() }
        more.setOnClickListener { showMenu() }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
            override fun afterTextChanged(s: Editable?) {
                // Searching ends a row edit but the person is still typing in the search field:
                // keep the phone's keyboard and the field's focus.
                if (draft?.original != null) stopEditing(keepKeyboard = true)
                render()
            }
        })
        search.setOnFocusChangeListener { _, focused -> if (focused) closeSpelling(keep = true) }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                when {
                    spelling != null -> closeSpelling(keep = true)
                    draft != null -> stopEditing()
                    else -> finish()
                }
            }
        })
    }

    // The keyboard may have saved words while this screen was away.
    override fun onResume() {
        super.onResume()
        reload()
    }

    override fun onDestroy() {
        confirm?.dismiss()
        confirm = null
        spelling?.editor?.close()
        spelling = null
        super.onDestroy()
    }

    private fun reload() {
        try {
            words = store.load()
        } catch (_: IOException) {
            showFailure()
        }
        render()
    }

    private fun render() {
        val query = search.text.toString()
        val matches = SavedWordsFilter.visible(words, query)
        adapter.submit(matches, draft)
        val long = SavedWordsFilter.showsSearch(words.size)
        searchBox.visibility = if (long) View.VISIBLE else View.GONE
        thumb.visibility = if (long) View.VISIBLE else View.GONE
        count.text = SavedWordsFilter.countLabel(matches.size, words.size, query)
        empty.visibility = if (words.isEmpty() && draft == null) View.VISIBLE else View.GONE
        more.visibility = if (words.isEmpty()) View.GONE else View.VISIBLE
        thumb.invalidate()
    }

    // ── Editing ───────────────────────────────────────────────────────────────

    private fun startNewWord() {
        closeSpelling(keep = false)
        draft = SavedWordsAdapter.Draft(original = null, roman = "", khmer = "")
        render()
        list.scrollToPosition(0)
        list.post { adapter.editHolder?.focusRoman() }
    }

    override fun onRowTapped(word: PersonalWord) {
        closeSpelling(keep = false)
        draft = SavedWordsAdapter.Draft(original = word, roman = word.roman, khmer = word.khmer)
        render()
        // The Khmer opens straight into the spelling keyboard.
        list.post { adapter.editHolder?.focusKhmer() }
    }

    // Ends the row edit. `keepKeyboard` leaves the phone's keyboard up and the focus where it is
    // (the search field), like iOS stopEditing(keepKeyboard:).
    private fun stopEditing(keepKeyboard: Boolean = false) {
        closeSpelling(keep = false)
        if (!keepKeyboard) {
            hidePhoneKeyboard()
            currentFocus?.clearFocus()
        }
        draft = null
        render()
    }

    override fun onDraftChanged() {
        spelling?.let { it.strip.render(draft?.roman.orEmpty(), it.snapshot) }
    }

    // The edit card's លុប. A word added with + and never saved just closes; a saved word asks
    // first, and the edit stays open (spelling panel or phone keyboard as it was) on បោះបង់.
    override fun onDelete() {
        val d = draft ?: return
        val original = d.original
        if (original == null) {
            stopEditing()
            return
        }
        confirmDelete(original) { if (delete(original)) stopEditing() }
    }

    override fun onDone() {
        val d = draft ?: return
        val roman = SavedWordsFilter.clean(d.roman)
        val khmer = SavedWordsFilter.clean(d.khmer)
        if (!SavedWordsFilter.canSave(roman, khmer)) return
        val word = PersonalWord(roman, khmer)
        val original = d.original
        try {
            when {
                original == null -> store.add(roman, khmer)
                original != word -> store.replace(original, word)
            }
            words = store.load()
        } catch (_: IOException) {
            showFailure()
            return
        }
        stopEditing()
    }

    // ── Spelling panel (the Khmer field) ──────────────────────────────────────

    override fun onKhmerFieldTapped(cursor: Int) {
        val open = spelling
        if (open != null) {
            spellEdit { it.setCursor(cursor.coerceIn(0, open.snapshot.text.length)) }
            return
        }
        hidePhoneKeyboard()
        val initial = draft?.khmer.orEmpty()
        val ctx = keyboardContext(this, dark = true)
        val strip = SpellStripView(ctx)
        val keys = SpellKeyAreaView(ctx)
        val spell = Spelling(KhmerSpellEditor(initial), strip, keys, before = initial)
        spelling = spell

        strip.onCancel = { closeSpelling(keep = false) }
        strip.onSave = ::saveFromStrip
        strip.onSetCursor = { index -> spellEdit { it.setCursor(index) } }
        strip.onSelectSyllable = { index -> spellEdit { it.selectSyllable(index) } }
        keys.onTab = { tab -> spellEdit { it.setTab(tab) } }
        keys.onPart = { index -> spellEdit { SpellKeyRowSpec.selectPart(it, index) } }
        keys.onText = { text -> spellEdit { it.press(text) } }
        keys.onCoeng = { spellEdit { it.toggleCoeng() } }
        keys.onBackspace = { spellEdit { it.backspace() } }

        spellPanel.removeAllViews()
        spellPanel.setBackgroundColor(GlassColorSpec.keyboardBackground(true) or (0xFF shl 24))
        spellPanel.addView(strip, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(STRIP_DP)))
        spellPanel.addView(keys, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(KEYS_DP)))
        spellPanel.visibility = View.VISIBLE
        if (cursor in 0..initial.length) spell.snapshot = spell.editor.setCursor(cursor)
        showSpelling(spell)
        val position = adapter.editPosition()
        if (position >= 0) list.post { list.scrollToPosition(position) }
    }

    override fun onRomanFieldFocused() {
        closeSpelling(keep = true)
        showPhoneKeyboard()
    }

    private fun spellEdit(change: (KhmerSpellEditor) -> SpellSnapshot) {
        val spell = spelling ?: return
        spell.snapshot = change(spell.editor)
        showSpelling(spell)
    }

    private fun showSpelling(spell: Spelling) {
        spell.strip.render(draft?.roman.orEmpty(), spell.snapshot)
        spell.keys.render(spell.snapshot)
        draft?.khmer = spell.snapshot.text
        adapter.editHolder?.showKhmer(spell.snapshot.text, spell.snapshot.cursor)
    }

    // The strip's រក្សាទុក: keep the spelling and, when the roman is there too, save the row.
    private fun saveFromStrip() {
        closeSpelling(keep = true)
        val d = draft ?: return
        if (SavedWordsFilter.canSave(d.roman, d.khmer)) onDone() else adapter.editHolder?.focusRoman()
    }

    // Closes the panel; `keep` false puts back the Khmer it opened on (✕).
    private fun closeSpelling(keep: Boolean) {
        val spell = spelling ?: return
        spelling = null
        spell.editor.close()
        spellPanel.removeAllViews()
        spellPanel.visibility = View.GONE
        if (!keep) {
            draft?.khmer = spell.before
            adapter.editHolder?.showKhmer(spell.before, spell.before.length)
        }
    }

    // ── Delete ────────────────────────────────────────────────────────────────

    // Asks «លុបពាក្យនេះ?» with the word («មីលី · meyli»). លុប runs `onDelete`; បោះបង់, Back or a
    // tap outside runs `onKeep` and leaves the word.
    private fun confirmDelete(word: PersonalWord, onKeep: () -> Unit = {}, onDelete: () -> Unit) {
        confirm?.dismiss()
        var deleting = false
        val themed = ContextThemeWrapper(this, com.google.android.material.R.style.ThemeOverlay_MaterialComponents_Dark)
        confirm = MaterialAlertDialogBuilder(themed, R.style.ThemeOverlay_Khmerime_DeleteDialog)
            .setTitle(R.string.saved_words_delete_title)
            .setMessage(SavedWordsFilter.deleteMessage(word))
            .setNegativeButton(R.string.saved_words_cancel, null)
            .setPositiveButton(R.string.saved_words_delete) { _, _ -> deleting = true }
            .setOnDismissListener {
                confirm = null
                if (deleting) onDelete() else onKeep()
            }
            .show()
    }

    // Writes the delete; false (and a message) when it could not be saved.
    private fun delete(word: PersonalWord): Boolean {
        try {
            store.remove(word)
            words = store.load()
        } catch (_: IOException) {
            showFailure()
            render()
            return false
        }
        render()
        return true
    }

    private inner class SwipeToDelete : ItemTouchHelper.SimpleCallback(0, ItemTouchHelper.LEFT) {
        override fun getSwipeDirs(recyclerView: RecyclerView, holder: RecyclerView.ViewHolder): Int =
            if (draft != null) 0 else super.getSwipeDirs(recyclerView, holder)

        override fun onMove(rv: RecyclerView, a: RecyclerView.ViewHolder, b: RecyclerView.ViewHolder) = false

        // The row slides away, then the confirm box asks; បោះបង់ brings the row back.
        override fun onSwiped(holder: RecyclerView.ViewHolder, direction: Int) {
            val word = adapter.wordAt(holder.adapterPosition)
            if (word == null) render() else confirmDelete(word, onKeep = ::render) { delete(word) }
        }

        // Fade the row as it slides away.
        override fun onChildDraw(
            c: Canvas,
            rv: RecyclerView,
            holder: RecyclerView.ViewHolder,
            dX: Float,
            dY: Float,
            actionState: Int,
            active: Boolean,
        ) {
            holder.itemView.alpha = 1f - minOf(1f, kotlin.math.abs(dX) / holder.itemView.width.coerceAtLeast(1))
            super.onChildDraw(c, rv, holder, dX, dY, actionState, active)
        }

        override fun clearView(rv: RecyclerView, holder: RecyclerView.ViewHolder) {
            super.clearView(rv, holder)
            holder.itemView.alpha = 1f
        }
    }

    // ── Export ────────────────────────────────────────────────────────────────

    private fun showMenu() {
        val themed = ContextThemeWrapper(this, com.google.android.material.R.style.ThemeOverlay_MaterialComponents_Dark)
        PopupMenu(themed, more, Gravity.END).apply {
            menu.add(R.string.saved_words_export)
            setOnMenuItemClickListener { export(); true }
        }.show()
    }

    // Shares personal_words.tsv as it is, named khmerime-words.tsv. The copy handed to the
    // share sheet sits in the cache; the list itself stays in the files dir.
    private fun export() {
        val shared = try {
            val source = File(filesDir, PersonalWordsStore.FILE_NAME)
            val dir = File(cacheDir, SHARE_DIR).apply { mkdirs() }
            File(dir, EXPORT_NAME).also { source.copyTo(it, overwrite = true) }
        } catch (_: IOException) {
            showFailure()
            return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shared)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = EXPORT_MIME
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(EXPORT_NAME, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, getString(R.string.saved_words_export)))
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private fun showFailure() {
        Toast.makeText(this, R.string.saved_words_save_failed, Toast.LENGTH_SHORT).show()
    }

    private fun showPhoneKeyboard() {
        val field = currentFocus ?: return
        getSystemService(InputMethodManager::class.java)?.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun hidePhoneKeyboard() {
        val token = window.decorView.windowToken ?: return
        getSystemService(InputMethodManager::class.java)?.hideSoftInputFromWindow(token, 0)
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private companion object {
        const val STRIP_DP = 60
        // The keyboard's key layer plus its candidate row, as in spell mode.
        const val KEYS_DP = 268
        const val SHARE_DIR = "share"
        const val EXPORT_NAME = "khmerime-words.tsv"
        const val EXPORT_MIME = "text/tab-separated-values"
    }
}
