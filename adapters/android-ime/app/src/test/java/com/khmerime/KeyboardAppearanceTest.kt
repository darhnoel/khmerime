package com.khmerime

import com.khmerime.input.KeyboardAppearance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardAppearanceTest {

    @Test
    fun fromKeyReadsEachStoredValue() {
        assertEquals(KeyboardAppearance.System, KeyboardAppearance.fromKey("system"))
        assertEquals(KeyboardAppearance.Light, KeyboardAppearance.fromKey("light"))
        assertEquals(KeyboardAppearance.Dark, KeyboardAppearance.fromKey("dark"))
    }

    @Test
    fun unknownOrMissingValueFollowsThePhone() {
        assertEquals(KeyboardAppearance.System, KeyboardAppearance.fromKey(null))
        assertEquals(KeyboardAppearance.System, KeyboardAppearance.fromKey("sepia"))
    }

    @Test
    fun systemFollowsThePhone() {
        assertTrue(KeyboardAppearance.System.isDark(systemDark = true))
        assertFalse(KeyboardAppearance.System.isDark(systemDark = false))
    }

    @Test
    fun lightAndDarkIgnoreThePhone() {
        assertFalse(KeyboardAppearance.Light.isDark(systemDark = true))
        assertTrue(KeyboardAppearance.Dark.isDark(systemDark = false))
    }
}
