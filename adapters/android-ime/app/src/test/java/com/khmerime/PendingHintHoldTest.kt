package com.khmerime

import com.khmerime.views.PendingHintHold
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingHintHoldTest {
    private val log = mutableListOf<String>()
    private val hold = PendingHintHold()

    @Test fun anotherKeyDown_supersedesTheHeldKeyOnce() {
        val h = Any()
        hold.hold(h) { log += "h" }
        hold.supersede()
        hold.supersede()
        assertEquals(listOf("h"), log)
    }

    @Test fun releaseBeforeAnyOtherKey_leavesNothingToSupersede() {
        val h = Any()
        hold.hold(h) { log += "h" }
        assertTrue(hold.release(h))
        hold.supersede()
        assertEquals(emptyList<String>(), log)
    }

    @Test fun release_afterBeingSuperseded_reportsNotPending() {
        val h = Any()
        hold.hold(h) { log += "h" }
        hold.supersede()
        assertFalse(hold.release(h))
    }

    @Test fun releaseByAnotherKey_doesNotClearTheHeldOne() {
        val h = Any()
        val j = Any()
        hold.hold(h) { log += "h" }
        assertFalse(hold.release(j))
        hold.supersede()
        assertEquals(listOf("h"), log)
    }

    @Test fun holdingASecondHintedKey_supersedesTheFirstFirst() {
        val h = Any()
        val d = Any()
        hold.hold(h) { log += "h" }
        hold.hold(d) { log += "d" }
        assertEquals(listOf("h"), log)
        hold.supersede()
        assertEquals(listOf("h", "d"), log)
    }
}
