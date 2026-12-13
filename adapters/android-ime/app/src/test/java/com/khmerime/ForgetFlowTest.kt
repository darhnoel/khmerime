package com.khmerime

import com.khmerime.input.Cancellable
import com.khmerime.input.ForgetFlow
import com.khmerime.input.ForgetTarget
import com.khmerime.input.ForgetUi
import com.khmerime.input.NextWordItem
import com.khmerime.input.UNDO_MS
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// ForgetFlowTest
// ==============
// The Forget card and its Undo notice as pure state: a fake clock stands in for the main Looper.

class ForgetFlowTest {

    // Runs each scheduled block once the clock reaches its time.
    private class FakeClock {
        var now = 0L
        private val pending = mutableListOf<Pair<Long, () -> Unit>>()

        fun schedule(delayMs: Long, block: () -> Unit): Cancellable {
            val entry = (now + delayMs) to block
            pending.add(entry)
            return Cancellable { pending.remove(entry) }
        }

        fun advanceBy(ms: Long) {
            now += ms
            val due = pending.filter { it.first <= now }
            pending.removeAll(due)
            due.forEach { it.second() }
        }
    }

    private class Harness {
        val clock = FakeClock()
        val forgotten = mutableListOf<ForgetTarget>()
        val restored = mutableListOf<ForgetTarget>()
        val shown = mutableListOf<ForgetUi>()
        val flow = ForgetFlow(
            schedule = clock::schedule,
            forget = { target ->
                forgotten.add(target)
                ({ restored.add(target) })
            },
            onChange = { shown.add(it) },
        )
    }

    private val learned = NextWordItem("ខ្ញុំ", learned = true)

    @Test
    fun forget_showsNotice_thenUndoRestores() {
        val h = Harness()

        assertTrue(h.flow.longPress(learned))
        assertEquals(ForgetUi.Card(ForgetTarget.Learned("ខ្ញុំ")), h.flow.ui)

        h.flow.confirm()

        assertEquals(listOf<ForgetTarget>(ForgetTarget.Learned("ខ្ញុំ")), h.forgotten)
        assertEquals(ForgetUi.Notice("ខ្ញុំ"), h.flow.ui)

        h.flow.undo()

        assertEquals(listOf<ForgetTarget>(ForgetTarget.Learned("ខ្ញុំ")), h.restored)
        assertEquals(ForgetUi.Hidden, h.flow.ui)

        h.clock.advanceBy(UNDO_MS)
        assertEquals("the ended notice schedules nothing more", ForgetUi.Hidden, h.shown.last())
        assertEquals(1, h.restored.size)
    }

    @Test
    fun notice_expiresAfterUndoMs() {
        val h = Harness()
        h.flow.longPress(learned)
        h.flow.confirm()

        h.clock.advanceBy(UNDO_MS - 1)
        assertEquals(ForgetUi.Notice("ខ្ញុំ"), h.flow.ui)

        h.clock.advanceBy(1)
        assertEquals(ForgetUi.Hidden, h.flow.ui)

        h.flow.undo()
        assertTrue("Undo after the window restores nothing", h.restored.isEmpty())
    }

    @Test
    fun builtinItem_longPress_showsNoCard() {
        val h = Harness()

        assertFalse(h.flow.longPress(NextWordItem("ខ្ញុំ", learned = false)))

        assertEquals(ForgetUi.Hidden, h.flow.ui)
        assertTrue(h.shown.isEmpty())
    }

    @Test
    fun savedWord_longPress_showsTheSameCard_andForgetsTheSavedEntry() {
        val h = Harness()

        h.flow.longPressSaved(roman = "khnhom", khmer = "ខ្ញុំ")
        h.flow.confirm()

        assertEquals(listOf<ForgetTarget>(ForgetTarget.Saved("khnhom", "ខ្ញុំ")), h.forgotten)
        assertEquals(ForgetUi.Notice("ខ្ញុំ"), h.flow.ui)
    }

    @Test
    fun tapOutside_closesTheCard_andForgetsNothing() {
        val h = Harness()
        h.flow.longPress(learned)

        h.flow.dismiss()
        h.flow.confirm()

        assertEquals(ForgetUi.Hidden, h.flow.ui)
        assertTrue(h.forgotten.isEmpty())
    }

    @Test
    fun nothingForgotten_closesTheCard_withNoNotice() {
        val clock = FakeClock()
        val flow = ForgetFlow(schedule = clock::schedule, forget = { null }, onChange = {})
        flow.longPress(learned)

        flow.confirm()

        assertEquals(ForgetUi.Hidden, flow.ui)
    }

    @Test
    fun reset_endsTheNotice_andItsUndo() {
        val h = Harness()
        h.flow.longPress(learned)
        h.flow.confirm()

        h.flow.reset()
        h.flow.undo()

        assertEquals(ForgetUi.Hidden, h.flow.ui)
        assertTrue(h.restored.isEmpty())
    }
}
