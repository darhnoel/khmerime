package com.khmerime

import com.khmerime.input.ForgottenPair
import com.khmerime.input.NextWordItem
import com.khmerime.input.NextWordKind
import com.khmerime.input.NextWordRow
import org.junit.Assert.assertEquals
import org.junit.Test

// The JSON the Rust bridge sends for the next-word row and for a forgotten pair.
class NextWordRowTest {
    @Test
    fun parses_start_row() {
        val row = NextWordRow.parse("""{"kind":"start","items":[{"text":"ខ្ញុំ","learned":true},{"text":"សួស្តី","learned":false}]}""")

        assertEquals(NextWordKind.Start, row.kind)
        assertEquals(listOf(NextWordItem("ខ្ញុំ", true), NextWordItem("សួស្តី", false)), row.items)
    }

    @Test
    fun parses_next_row() {
        val row = NextWordRow.parse("""{"kind":"next","items":[{"text":"ទៅ","learned":false}]}""")

        assertEquals(NextWordKind.Next, row.kind)
        assertEquals(listOf(NextWordItem("ទៅ", false)), row.items)
    }

    @Test
    fun parses_digits_row() {
        val row = NextWordRow.parse("""{"kind":"digits","items":[]}""")

        assertEquals(NextWordKind.Digits, row.kind)
        assertEquals(emptyList<NextWordItem>(), row.items)
    }

    @Test
    fun parses_forgotten_pair_and_empty_means_nothing() {
        assertEquals(
            ForgottenPair("<s>", "ខ្ញុំ", 1),
            ForgottenPair.parse("""{"previous":"<s>","word":"ខ្ញុំ","count":1}"""),
        )
        assertEquals(null, ForgottenPair.parse(""))
    }

    @Test
    fun forgotten_pair_serializes_back_to_the_bridge_json() {
        val json = ForgottenPair("<s>", "ខ្ញុំ", 3).toJson()

        assertEquals(ForgottenPair("<s>", "ខ្ញុំ", 3), ForgottenPair.parse(json))
    }
}
