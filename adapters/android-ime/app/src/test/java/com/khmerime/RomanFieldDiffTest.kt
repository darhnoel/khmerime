package com.khmerime

import com.khmerime.input.FieldEdit
import com.khmerime.input.romanFieldDiff
import org.junit.Assert.assertEquals
import org.junit.Test

class RomanFieldDiffTest {
    @Test
    fun backspaceMidRomanRewritesOnlyTheTail() =
        assertEquals(FieldEdit(6, "phsar"), romanFieldDiff("knhomtouphsar", "knhomtophsar"))

    @Test
    fun letterMidRomanRewritesOnlyTheTail() =
        assertEquals(FieldEdit(5, "vphsar"), romanFieldDiff("knhomtophsar", "knhomtovphsar"))

    @Test
    fun appendAtTheEndDeletesNothing() =
        assertEquals(FieldEdit(0, "a"), romanFieldDiff("knhom", "knhoma"))

    @Test
    fun sameTextIsNoEdit() = assertEquals(FieldEdit(0, ""), romanFieldDiff("ab", "ab"))
}
