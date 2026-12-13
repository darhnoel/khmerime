package com.khmerime

import com.khmerime.input.LearnedWordsStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

// The learned-words file: the session's TSV body, kept whole in the app's files dir.
class LearnedWordsStoreTest {
    @get:Rule
    val dir = TemporaryFolder()

    private fun store() = LearnedWordsStore(dir.root)
    private val file: File get() = File(dir.root, "learned_words.tsv")

    @Test
    fun save_then_load_round_trips() {
        val store = store()
        val tsv = "h\tខ្ញុំ\t3\np\t<s>\tខ្ញុំ\t2\n"
        store.load()

        assertNull(store.save(tsv))

        assertEquals(tsv, file.readText(Charsets.UTF_8))
        assertEquals(tsv, store().load())
    }

    @Test
    fun save_afterExternalClear_reloadsInsteadOfOverwriting() {
        file.writeText("h\tខ្ញុំ\t3\n", Charsets.UTF_8)
        val store = store()
        store.load()
        store().clear()

        assertEquals("", store.save("h\tខ្ញុំ\t3"))

        assertEquals("", file.readText(Charsets.UTF_8))
    }

    @Test
    fun save_afterExternalClear_thenSaveAgainWrites() {
        val store = store()
        store.load()
        store().clear()
        store.save("h\tខ្ញុំ\t3\n")

        assertNull(store.save("h\tខ្ញុំ\t4\n"))

        assertEquals("h\tខ្ញុំ\t4\n", file.readText(Charsets.UTF_8))
    }

    @Test
    fun save_beforeAnyLoad_doesNotOverwriteTheFile() {
        file.writeText("h\tខ្ញុំ\t3\n", Charsets.UTF_8)

        assertEquals("h\tខ្ញុំ\t3\n", store().save("h\tខ្ញុំ\t9\n"))

        assertEquals("h\tខ្ញុំ\t3\n", file.readText(Charsets.UTF_8))
    }

    @Test
    fun loadIfChanged_returnsNull_whenUntouched() {
        val store = store()
        file.writeText("h\tខ្ញុំ\t3\n", Charsets.UTF_8)
        assertEquals("first look reads the file", "h\tខ្ញុំ\t3\n", store.loadIfChanged())
        assertNull("nothing changed since", store.loadIfChanged())

        file.writeText("h\tខ្ញុំ\t3\nh\tខ្ញុំ\t4\n", Charsets.UTF_8)
        assertEquals("h\tខ្ញុំ\t3\nh\tខ្ញុំ\t4\n", store.loadIfChanged())
    }

    @Test
    fun loadIfChanged_returnsNull_afterOwnSave() {
        val store = store()
        store.load()
        store.save("h\tខ្ញុំ\t3\n")

        assertNull(store.loadIfChanged())
    }

    @Test
    fun missingFileLoadsEmpty() {
        assertEquals("", store().load())
    }

    @Test
    fun clear_writesAnEmptyFile() {
        file.writeText("h\tខ្ញុំ\t3\n", Charsets.UTF_8)
        val store = store()
        store.load()

        store.clear()

        assertEquals(true, file.exists())
        assertEquals("", file.readText(Charsets.UTF_8))
        assertNull("the store's own clear is not a foreign change", store.loadIfChanged())
    }

    @Test
    fun writeIsAtomic() {
        val store = store()
        store.load()
        store.save("h\tខ្ញុំ\t3\n")

        assertFalse("tmp file is renamed into place", File(dir.root, "learned_words.tsv.tmp").exists())
    }

    @Test
    fun failedRenameKeepsTheFileAndThrows() {
        file.writeText("h\tខ្ញុំ\t3\n", Charsets.UTF_8)
        val store = LearnedWordsStore(dir.root, rename = { _, _ -> false })
        store.load()

        assertThrows(java.io.IOException::class.java) { store.save("h\tខ្ញុំ\t9\n") }

        assertEquals("h\tខ្ញុំ\t3\n", file.readText(Charsets.UTF_8))
    }
}
