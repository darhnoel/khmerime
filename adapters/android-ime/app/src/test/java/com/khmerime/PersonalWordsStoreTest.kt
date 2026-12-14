package com.khmerime

import com.khmerime.input.PersonalWord
import com.khmerime.input.PersonalWordsStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

// The saved-words file: UTF-8 `roman<TAB>khmer` lines, oldest first, in the app's files dir.
class PersonalWordsStoreTest {
    @get:Rule
    val dir = TemporaryFolder()

    private fun store() = PersonalWordsStore(dir.root)
    private val file: File get() = File(dir.root, "personal_words.tsv")

    @Test
    fun addThenLoadKeepsOrder() {
        val store = store()
        store.add("meyli", "ម៉ីលិ")
        store.add("sorali", "សុរាលិ")

        assertEquals(
            listOf(PersonalWord("meyli", "ម៉ីលិ"), PersonalWord("sorali", "សុរាលិ")),
            store().load(),
        )
        assertEquals("meyli\tម៉ីលិ\nsorali\tសុរាលិ\n", file.readText(Charsets.UTF_8))
        assertEquals("meyli\tម៉ីលិ\nsorali\tសុរាលិ\n", store.tsv())
    }

    @Test
    fun identicalPairMovesToEnd() {
        val store = store()
        store.add("meyli", "ម៉ីលិ")
        store.add("sorali", "សុរាលិ")
        store.add("meyli", "ម៉ីលិ")

        assertEquals(
            listOf(PersonalWord("sorali", "សុរាលិ"), PersonalWord("meyli", "ម៉ីលិ")),
            store.load(),
        )
    }

    @Test
    fun loadsSharedFixtureSkippingBadLines() {
        file.writeText("meyli\tម៉ីលិ\r\n\nbroken line\nsorali\tសុរាលិ\n", Charsets.UTF_8)

        assertEquals(
            listOf(PersonalWord("meyli", "ម៉ីលិ"), PersonalWord("sorali", "សុរាលិ")),
            store().load(),
        )
    }

    @Test
    fun loadIfChangedReturnsNullWhenUntouched() {
        val store = store()
        file.writeText("meyli\tម៉ីលិ\n", Charsets.UTF_8)
        assertNotNull("first look reads the file", store.loadIfChanged())
        assertNull("nothing changed since", store.loadIfChanged())

        file.writeText("meyli\tម៉ីលិ\nsorali\tសុរាលិ\n", Charsets.UTF_8)
        assertEquals(2, store.loadIfChanged()?.size)
    }

    @Test
    fun missingFileLoadsEmpty() {
        assertEquals(emptyList<PersonalWord>(), store().load())
        assertEquals("", store().tsv())
    }

    @Test
    fun writeIsAtomic() {
        val store = store()
        store.add("meyli", "ម៉ីលិ")

        assertFalse("tmp file is renamed into place", File(dir.root, "personal_words.tsv.tmp").exists())
        assertEquals("meyli\tម៉ីលិ\n", file.readText(Charsets.UTF_8))
    }

    @Test
    fun removeAndReplaceKeepTheOthersInPlace() {
        val store = store()
        store.add("a", "ក")
        store.add("b", "ខ")
        store.add("c", "គ")

        store.replace(PersonalWord("b", "ខ"), PersonalWord("bb", "ខខ"))
        store.remove(PersonalWord("a", "ក"))

        assertEquals(listOf(PersonalWord("bb", "ខខ"), PersonalWord("c", "គ")), store.load())
    }

    @Test
    fun insertPutsAWordBackWhereItWas() {
        val store = store()
        store.add("a", "ក")
        store.add("b", "ខ")
        store.add("c", "គ")
        store.remove(PersonalWord("b", "ខ"))

        store.insert(1, PersonalWord("b", "ខ"))

        assertEquals(listOf("a", "b", "c"), store.load().map { it.roman })
    }

    @Test
    fun forgetRemovesTheSavedEntryMatchedLikeTheKeyboard_andRestorePutsItBack() {
        val store = store()
        store.add("a", "ក")
        store.add("Mey-li", "ម៉ីលិ")
        store.add("meyli", "ម៉ីលី")
        store.add("c", "គ")

        val removed = store.forget("meyli", "ម៉ីលិ")

        assertEquals(listOf("a", "meyli", "c"), store.load().map { it.roman })
        assertEquals(listOf(PersonalWord("Mey-li", "ម៉ីលិ")), removed.map { it.value })

        store.restore(removed)

        assertEquals(listOf("a", "Mey-li", "meyli", "c"), store.load().map { it.roman })
    }

    @Test
    fun forgetWithNoMatchWritesNothing() {
        val store = store()
        store.add("a", "ក")

        assertEquals(emptyList<IndexedValue<PersonalWord>>(), store.forget("a", "ខ"))
        assertEquals(listOf(PersonalWord("a", "ក")), store.load())
    }

    @Test
    fun insertPastTheEndAppendsAndSkipsAPairAlreadyThere() {
        val store = store()
        store.add("a", "ក")

        store.insert(5, PersonalWord("b", "ខ"))
        store.insert(0, PersonalWord("b", "ខ"))

        assertEquals(listOf("a", "b"), store.load().map { it.roman })
    }

    @Test
    fun replaceOntoAnExistingPairKeepsOneCopy() {
        val store = store()
        store.add("a", "ក")
        store.add("b", "ខ")

        store.replace(PersonalWord("a", "ក"), PersonalWord("b", "ខ"))

        assertEquals(listOf(PersonalWord("b", "ខ")), store.load())
    }

    @Test
    fun failedRenameKeepsTheSavedListAndThrows() {
        file.writeText("meyli\tម៉ីលិ\n", Charsets.UTF_8)
        val store = PersonalWordsStore(dir.root, rename = { _, _ -> false })

        assertThrows(java.io.IOException::class.java) { store.add("sorali", "សុរាលិ") }

        assertEquals("the live file is untouched", "meyli\tម៉ីលិ\n", file.readText(Charsets.UTF_8))
        assertEquals(listOf(PersonalWord("meyli", "ម៉ីលិ")), store.load())
    }

    // The keyboard's Save: the words file body for the session, or null when the write failed
    // (the keyboard then shows មិនអាចរក្សាទុកបាន and stays in spell mode).
    @Test
    fun saveForKeyboardGivesTheFileBody() {
        assertEquals("meyli\tម៉ីលិ\n", store().saveForKeyboard("meyli", "ម៉ីលិ"))
    }

    @Test
    fun saveForKeyboardIsNullWhenTheWriteFails() {
        file.writeText("meyli\tម៉ីលិ\n", Charsets.UTF_8)
        val store = PersonalWordsStore(dir.root, rename = { _, _ -> false })

        assertNull(store.saveForKeyboard("sorali", "សុរាលិ"))
        assertEquals("the live file is untouched", "meyli\tម៉ីលិ\n", file.readText(Charsets.UTF_8))
    }
}
