package com.khmerime

import com.khmerime.input.KhmerCaretStep
import org.junit.Assert.assertEquals
import org.junit.Test

class KhmerCaretStepTest {

    @Test
    fun subscriptStaysWithItsConsonant() {
        assertEquals(5, KhmerCaretStep.left("ខ្ញុំ"))
        assertEquals(5, KhmerCaretStep.right("ខ្ញុំ"))
    }

    @Test
    fun lastClusterOnly() {
        assertEquals(1, KhmerCaretStep.left("ទៅផ្សារ"))
        assertEquals(4, KhmerCaretStep.left("ទៅផ្សា"))
    }

    @Test
    fun doubleSubscriptIsOneStep() = assertEquals(6, KhmerCaretStep.right("ស្ត្រី"))

    @Test
    fun emojiIsOneStep() {
        assertEquals(2, KhmerCaretStep.left("a👍"))
        assertEquals(2, KhmerCaretStep.right("👍a"))
    }

    @Test
    fun edgesReturnZero() {
        assertEquals(0, KhmerCaretStep.left(""))
        assertEquals(0, KhmerCaretStep.right(""))
    }
}
