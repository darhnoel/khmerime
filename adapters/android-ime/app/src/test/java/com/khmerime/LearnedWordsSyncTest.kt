package com.khmerime

import com.khmerime.input.ForgottenPair
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.LearnedWordsStore
import com.khmerime.input.LearnedWordsSync
import com.khmerime.input.SynchronousDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.Executor

// The learned-words file I/O runs on its own executor, off the main thread and the session queue.
class LearnedWordsSyncTest {
    @get:Rule
    val dir = TemporaryFolder()

    private val file: File get() = File(dir.root, LearnedWordsStore.FILE_NAME)

    // Holds file work until the test runs it.
    private class RecordingExecutor : Executor {
        val tasks = ArrayDeque<Runnable>()
        override fun execute(command: Runnable) {
            tasks.addLast(command)
        }
        fun runAll() {
            while (tasks.isNotEmpty()) tasks.removeFirst().run()
        }
    }

    private val pair = "p\tខ្ញុំ\tទៅ\t3\n"

    @Test
    fun save_writesTheFileOnTheIoExecutor() {
        val io = RecordingExecutor()
        val sync = LearnedWordsSync(LearnedWordsStore(dir.root), SynchronousDispatcher(), io)
        val session = KhmerImeSession()
        sync.load(session)
        io.runAll()
        session.setLearnedWords(pair)
        session.restoreLearned(ForgottenPair("ខ្ញុំ", "ទៅ", 1))

        sync.save(session)

        assertEquals("the save waits for the io executor", 1, io.tasks.size)
        assertFalse(file.exists())
        io.runAll()
        assertEquals("p\tខ្ញុំ\tទៅ\t4\n", file.readText(Charsets.UTF_8))
    }

    @Test
    fun save_withNothingLearned_writesNothing() {
        val io = RecordingExecutor()
        val sync = LearnedWordsSync(LearnedWordsStore(dir.root), SynchronousDispatcher(), io)
        val session = KhmerImeSession()
        sync.load(session)
        io.runAll()

        sync.save(session)

        assertTrue(io.tasks.isEmpty())
        assertFalse(file.exists())
    }

    @Test
    fun load_handsTheSessionTheFile() {
        file.writeText(pair, Charsets.UTF_8)
        val sync = LearnedWordsSync(LearnedWordsStore(dir.root), SynchronousDispatcher(), Executor { it.run() })
        val session = KhmerImeSession()

        sync.load(session)

        assertEquals(pair, session.learnedWordsTsv())
    }

    @Test
    fun load_runsAdoptedOnMainOnlyWhenTheFileChanged() {
        file.writeText(pair, Charsets.UTF_8)
        val dispatcher = RecordingDispatcher()
        val sync = LearnedWordsSync(LearnedWordsStore(dir.root), dispatcher, Executor { it.run() })
        val session = KhmerImeSession()
        var adopted = 0

        sync.load(session) { adopted++ }

        assertEquals("the first look adopts the file", 1, adopted)
        assertEquals("the callback runs on main", 1, dispatcher.onMainCalls)
        assertEquals("the session holds the words before the callback", pair, session.learnedWordsTsv())

        sync.load(session) { adopted++ }

        assertEquals("an unchanged file adopts nothing", 1, adopted)
    }

    @Test
    fun save_afterTheFileChangedOnDisk_adoptsTheFile() {
        val sync = LearnedWordsSync(LearnedWordsStore(dir.root), SynchronousDispatcher(), Executor { it.run() })
        val session = KhmerImeSession()
        sync.load(session)
        session.restoreLearned(ForgottenPair("ខ្ញុំ", "ទៅ", 1))
        LearnedWordsStore(dir.root).clear()

        sync.save(session)

        assertEquals("", file.readText(Charsets.UTF_8))
        assertEquals("the session takes the cleared file", "", session.learnedWordsTsv())
    }
}
