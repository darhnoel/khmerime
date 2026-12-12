package com.khmerime

import com.khmerime.input.ShiftLatch
import com.khmerime.input.ShiftState
import org.junit.Assert.assertEquals
import org.junit.Test

// English mode Shift: one tap capitalises the next letter, a quick double tap
// locks capitals, and any tap while on turns it off. Same rules as the stock
// iOS and Gboard keyboards.
class ShiftLatchTest {

    @Test
    fun startsOff() {
        assertEquals(ShiftState.Off, ShiftLatch().state)
    }

    @Test
    fun oneTapCapitalisesOnlyTheNextLetter() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        assertEquals(ShiftState.Once, shift.state)
        shift.letterTyped()
        assertEquals(ShiftState.Off, shift.state)
    }

    @Test
    fun quickDoubleTapLocksCapitals() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        shift.tap(nowMs = ShiftLatch.DOUBLE_TAP_MS)
        assertEquals(ShiftState.Locked, shift.state)
        shift.letterTyped()
        shift.letterTyped()
        assertEquals(ShiftState.Locked, shift.state)
    }

    @Test
    fun slowSecondTapTurnsShiftOff() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        shift.tap(nowMs = ShiftLatch.DOUBLE_TAP_MS + 1)
        assertEquals(ShiftState.Off, shift.state)
    }

    @Test
    fun tapWhileLockedTurnsShiftOff() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        shift.tap(nowMs = 100)
        shift.tap(nowMs = 2_000)
        assertEquals(ShiftState.Off, shift.state)
    }

    @Test
    fun tapAfterLockReleasedStartsFreshOneShot() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        shift.tap(nowMs = 100)          // locked
        shift.tap(nowMs = 2_000)        // off
        shift.tap(nowMs = 2_100)        // quick tap after "off" is a new one-shot, not a lock
        assertEquals(ShiftState.Once, shift.state)
    }

    @Test
    fun resetTurnsShiftOff() {
        val shift = ShiftLatch()
        shift.tap(nowMs = 0)
        shift.tap(nowMs = 100)
        shift.reset()
        assertEquals(ShiftState.Off, shift.state)
    }

    @Test
    fun applyUppercasesOnlyWhileOn() {
        val shift = ShiftLatch()
        assertEquals("a", shift.apply("a"))
        shift.tap(nowMs = 0)
        assertEquals("A", shift.apply("a"))
    }
}
