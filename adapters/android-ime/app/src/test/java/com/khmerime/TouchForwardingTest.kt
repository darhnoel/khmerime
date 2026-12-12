package com.khmerime

import com.khmerime.views.TouchForwarding
import org.junit.Assert.assertEquals
import org.junit.Test

// A tap in the blank margin beside A or L is handed to that key at the nearest
// point on its edge, so the key's own press/release check accepts it.
class TouchForwardingTest {

    @Test
    fun pointLeftOfTheKeyLandsOnItsLeftEdge() {
        assertEquals(0f to 40f, TouchForwarding.clampInto(-20f, 40f, width = 90, height = 120))
    }

    @Test
    fun pointRightOfTheKeyLandsOnItsRightEdge() {
        assertEquals(89f to 40f, TouchForwarding.clampInto(130f, 40f, width = 90, height = 120))
    }

    @Test
    fun pointInsideTheKeyIsUnchanged() {
        assertEquals(30f to 40f, TouchForwarding.clampInto(30f, 40f, width = 90, height = 120))
    }

    @Test
    fun pointAboveOrBelowIsClampedVertically() {
        assertEquals(30f to 0f, TouchForwarding.clampInto(30f, -5f, width = 90, height = 120))
        assertEquals(30f to 119f, TouchForwarding.clampInto(30f, 400f, width = 90, height = 120))
    }
}
