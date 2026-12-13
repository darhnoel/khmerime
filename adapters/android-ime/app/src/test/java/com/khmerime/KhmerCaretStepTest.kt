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

    // The proxy reads the text before the selection's start for a left step and the text after
    // its end for a right step, so each step counts from that end and collapses the selection.
    @Test
    fun leftStepCountsFromTheSelectionStart() = assertEquals(5, KhmerCaretStep.caretAfter(10, 14, -5))

    @Test
    fun rightStepCountsFromTheSelectionEnd() = assertEquals(19, KhmerCaretStep.caretAfter(10, 14, 5))

    @Test
    fun reversedSelectionStillStepsFromTheMatchingEnd() {
        assertEquals(5, KhmerCaretStep.caretAfter(14, 10, -5))
        assertEquals(19, KhmerCaretStep.caretAfter(14, 10, 5))
    }

    @Test
    fun collapsedCaretStepsFromItself() = assertEquals(7, KhmerCaretStep.caretAfter(2, 2, 5))

    @Test
    fun unknownSelectionGivesNoCaret() = assertEquals(null, KhmerCaretStep.caretAfter(-1, -1, -1))
}
