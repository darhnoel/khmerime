package com.khmerime.input

import java.io.File
import java.io.FileOutputStream
import java.io.IOException

// PersonalWordsStore
// ==================
// The saved personal words on disk: `personal_words.tsv` in the app's files dir (kept across
// app updates and included in Auto Backup; never a cache dir). UTF-8, one `roman<TAB>khmer`
// line per word, `\n` line ends, oldest first. A bad line (blank, no tab) is skipped, the same
// rule as Rust `parse_personal_words_tsv`. Writes go to a temp file, synced to disk, then renamed
// into place, so a crash or power loss mid-write leaves the old list whole. `rename` is the
// rename step (a seam for tests).

class PersonalWordsStore(
    private val dir: File,
    private val rename: (from: File, to: File) -> Boolean = { from, to -> from.renameTo(to) },
) {

    private val file = File(dir, FILE_NAME)
    private val tmp = File(dir, "$FILE_NAME.tmp")

    // mtime + size of the file at the last load or write; null before the first look.
    private var seen: Pair<Long, Long>? = null

    fun load(): List<PersonalWord> {
        val words = if (file.exists()) parse(file.readText(Charsets.UTF_8)) else emptyList()
        seen = signature()
        return words
    }

    // The words when the file changed since the last load or write (for example the app's
    // saved-words list edited it), else null.
    fun loadIfChanged(): List<PersonalWord>? = if (signature() == seen) null else load()

    // Saves a word as the newest. Saving a pair that is already there moves it to the end.
    fun add(roman: String, khmer: String) {
        val word = PersonalWord(roman, khmer)
        write(load().filterNot { it == word } + word)
    }

    fun remove(word: PersonalWord) {
        write(load().filterNot { it == word })
    }

    // Puts a word back at `index` (clamped to the end), for restore after Forget. A pair that is
    // already there stays where it is.
    fun insert(index: Int, word: PersonalWord) {
        val words = load()
        if (word in words) return
        write(words.toMutableList().apply { add(index.coerceIn(0, size), word) })
    }

    // The keyboard's Forget on a ★ chip: removes the saved words that give `khmer` for `roman`,
    // matched as the keyboard matches them (case, symbols and spaces in the roman, and spaces in
    // the Khmer, are ignored). Returns them with where they stood, for restore; writes nothing
    // when none match.
    fun forget(roman: String, khmer: String): List<IndexedValue<PersonalWord>> {
        val key = romanKey(roman)
        val text = khmerKey(khmer)
        val words = load()
        val removed = words.withIndex().filter { romanKey(it.value.roman) == key && khmerKey(it.value.khmer) == text }
        if (removed.isNotEmpty()) write(words.filterIndexed { index, _ -> removed.none { it.index == index } })
        return removed
    }

    // Undo for forget: puts each word back where it stood.
    fun restore(removed: List<IndexedValue<PersonalWord>>) {
        removed.sortedBy { it.index }.forEach { insert(it.index, it.value) }
    }

    // Edits a word where it stands in the list. Editing it into a pair that is already saved
    // keeps one copy.
    fun replace(old: PersonalWord, new: PersonalWord) {
        write(load().map { if (it == old) new else it }.distinct())
    }

    // The file body for KhmerImeSession.setPersonalWords.
    fun tsv(): String = serialize(load())

    // The keyboard's Save: adds the word and gives the file body for the session, or null when
    // the list could not be written (the file on disk is then unchanged).
    fun saveForKeyboard(roman: String, khmer: String): String? = try {
        add(roman, khmer)
        tsv()
    } catch (_: IOException) {
        null
    }

    // Throws IOException when the list could not be saved; the file on disk is then unchanged.
    private fun write(words: List<PersonalWord>) {
        dir.mkdirs()
        FileOutputStream(tmp).use { out ->
            out.write(serialize(words).toByteArray(Charsets.UTF_8))
            out.fd.sync()
        }
        if (!rename(tmp, file)) {
            tmp.delete()
            throw IOException("could not save $FILE_NAME")
        }
        seen = signature()
    }

    private fun signature(): Pair<Long, Long> = file.lastModified() to file.length()

    companion object {
        const val FILE_NAME = "personal_words.tsv"

        fun parse(tsv: String): List<PersonalWord> = tsv.split('\n').mapNotNull { line ->
            val tab = line.indexOf('\t')
            if (tab < 0) return@mapNotNull null
            PersonalWord(line.substring(0, tab), line.substring(tab + 1).trimEnd('\r'))
        }

        fun serialize(words: List<PersonalWord>): String =
            words.joinToString(separator = "") { "${it.roman}\t${it.khmer}\n" }

        // Rust normalize_pack_key: ASCII letters, digits and `_`, lower-cased.
        private fun romanKey(roman: String): String =
            roman.filter { (it in 'a'..'z') || (it in 'A'..'Z') || (it in '0'..'9') || it == '_' }.lowercase()

        // Rust normalized_suggestion_key: whitespace removed.
        private fun khmerKey(khmer: String): String = khmer.filterNot { it.isWhitespace() }
    }
}
