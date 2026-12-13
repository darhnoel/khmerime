package com.khmerime.input

import java.io.File
import java.io.FileOutputStream
import java.io.IOException

// LearnedWordsStore
// =================
// The learned words on disk: `learned_words.tsv` in the app's files dir, the session's TSV body
// kept whole (`h<TAB>word<TAB>count` history lines, `p<TAB>previous<TAB>word<TAB>count` pair
// lines). The file is excluded from backup and device transfer. Writes go to a temp file, synced
// to disk, then renamed into place, so a crash or power loss mid-write leaves the old file whole.
// `rename` is the rename step (a seam for tests).
//
// Another process (the app's Forget card) can change the file while the keyboard runs. `save`
// compares the file's mtime and size with the last look; a changed file is handed back for the
// session to adopt and the write is skipped, so the keyboard never overwrites a clear.

class LearnedWordsStore(
    private val dir: File,
    private val rename: (from: File, to: File) -> Boolean = { from, to -> from.renameTo(to) },
) {

    private val file = File(dir, FILE_NAME)
    private val tmp = File(dir, "$FILE_NAME.tmp")

    // mtime + size of the file at the last load or write; null before the first look.
    private var seen: Pair<Long, Long>? = null

    // The file body; empty when there is no file.
    fun load(): String {
        val tsv = if (file.exists()) file.readText(Charsets.UTF_8) else ""
        seen = signature()
        return tsv
    }

    // The file body when it changed since the last load or save, else null.
    fun loadIfChanged(): String? = if (signature() == seen) null else load()

    // Writes `tsv` and returns null. When the file changed since the last load or save (or was
    // never loaded), nothing is written and the file's current body is returned for
    // KhmerImeSession.setLearnedWords. Throws IOException when the write fails; the file on disk
    // is then unchanged.
    fun save(tsv: String): String? {
        if (signature() != seen) return load()
        write(tsv)
        return null
    }

    // Empties the file. Throws IOException when the write fails.
    fun clear() = write("")

    private fun write(tsv: String) {
        dir.mkdirs()
        FileOutputStream(tmp).use { out ->
            out.write(tsv.toByteArray(Charsets.UTF_8))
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
        const val FILE_NAME = "learned_words.tsv"
    }
}
