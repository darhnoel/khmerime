package com.khmerime.views

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SpaceSlideTrackerTest {
    private fun tracker() = SpaceSlideTracker(deadZone = 12f, step = 10f)

    @Test
    fun insideTheDeadZoneIsATap() {
        val t = tracker()
        t.down(100f)
        assertEquals(0, t.move(111f))
        assertFalse(t.isSliding)
    }

    @Test
    fun stepsCountFromWhereTheSlideStarted() {
        val t = tracker()
        t.down(100f)
        assertEquals(0, t.move(113f))
        assertTrue(t.isSliding)
        assertEquals(1, t.move(123f))
        assertEquals(2, t.move(144f))
        assertEquals(-4, t.move(103f))
    }

    @Test
    fun slidingLeft() {
        val t = tracker()
        t.down(100f)
        t.move(87f)
        assertEquals(-1, t.move(77f))
    }

    @Test
    fun upResets() {
        val t = tracker()
        t.down(100f)
        t.move(130f)
        t.up()
        t.down(0f)
        assertFalse(t.isSliding)
        assertEquals(0, t.move(5f))
    }
}
