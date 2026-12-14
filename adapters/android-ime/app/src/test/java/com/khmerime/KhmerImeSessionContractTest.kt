package com.khmerime

import com.khmerime.input.KhmerImeSession
import com.khmerime.input.ForgottenPair
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.NextWordKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KhmerImeSessionContractTest {
    @Test
    fun moveRomanCursorReportsTheCursor() {
        val session = KhmerImeSession()
        session.focusIn()
        for (ch in "abc") session.processCharacter(ch.toString())

        assertEquals(2, session.moveRomanCursor(-1).romanCursor)
        assertEquals(null, session.moveRomanCursor(1).romanCursor)
    }

    @Test
    fun twoWordInputProducesSegmentEntries() {
        val session = KhmerImeSession()
        session.focusIn()

        var state = KhmerRenderState()
        for (ch in "khnhomtov") {
            state = session.processCharacter(ch.toString())
        }

        assertTrue(
            "khnhomtov must produce multiple segment entries; got ${state.segments}",
            state.segments.size >= 2,
        )
        assertTrue(
            "one segment should own candidate focus",
            state.segments.any { it.focused },
        )
    }

    @Test
    fun processDigitSelectsCandidateThroughSession() {
        val session = KhmerImeSession()
        session.focusIn()

        var state = KhmerRenderState()
        for (ch in "nhom") {
            state = session.processCharacter(ch.toString())
        }

        assertTrue("fixture must expose at least one candidate", state.candidates.isNotEmpty())

        val selected = session.processDigit(1)

        assertTrue(
            "digit selection should keep or produce candidates through the session",
            selected.candidates.isNotEmpty() || !selected.commitText.isNullOrEmpty(),
        )
    }

    @Test
    fun charPickModeMapsRomanLetterToKhmerCharacterCandidates() {
        val session = KhmerImeSession()
        session.focusIn()

        session.enterCharPick()
        val state = session.processCharacter("k")

        assertTrue(
            "CharPick candidates for k must include ក; got ${state.candidates}",
            state.candidates.contains("ក"),
        )

        val romanState = session.exitCharPick()
        assertTrue(
            "exiting CharPick must leave a clean roman render state",
            romanState.candidates.isEmpty() && romanState.preedit.isEmpty(),
        )
    }

    @Test
    fun phraseCandidatesExposeKhmerWholePhraseAlternatives() {
        val session = KhmerImeSession()
        session.focusIn()

        var state = KhmerRenderState()
        // "khnhom" has multiple Khmer readings (ខ្ញុំ / ខ្ញំ) → >= 2 phrase candidates.
        for (ch in "khnhom") {
            state = session.processCharacter(ch.toString())
        }

        assertTrue(
            "khnhom must expose >= 2 phrase candidates for the wheel; got ${state.phraseCandidates}",
            state.phraseCandidates.size >= 2,
        )
        assertTrue(
            "the top phrase candidate carries its segmentation",
            state.phraseCandidates.firstOrNull()?.segments?.isNotEmpty() == true,
        )
    }

    @Test
    fun selectPhraseMakesEnterCommitThatReading() {
        val session = KhmerImeSession()
        session.focusIn()

        var state = KhmerRenderState()
        for (ch in "khnhom") {
            state = session.processCharacter(ch.toString())
        }
        val wanted = state.phraseCandidates[1].text

        session.selectPhrase(1)
        val committed = session.processEnter().commitText

        assertEquals("selecting phrase 1 then Enter commits that reading", wanted, committed)
    }

    @Test
    fun personalWordFirstAndStarred() {
        val session = KhmerImeSession()
        session.focusIn()
        session.setPersonalWords("meyli\tម៉ីលិ")

        var state = KhmerRenderState()
        for (ch in "meyli") {
            state = session.processCharacter(ch.toString())
        }

        assertTrue("first phrase must be flagged personal", state.phraseCandidates[0].personal)
        assertEquals("ម៉ីលិ", state.phraseCandidates[0].text)
        assertEquals("ម៉ីលិ", state.candidates[0])
        assertTrue("candidatePersonal is parallel to candidates", state.candidatePersonal[0])
        assertEquals(state.candidates.size, state.candidatePersonal.size)
    }

    @Test
    fun spellTargetAndFinishSpellCommitTheSpelledWord() {
        val session = KhmerImeSession()
        session.focusIn()
        for (ch in "meyli") {
            session.processCharacter(ch.toString())
        }

        val target = session.spellTarget()!!
        assertEquals("meyli", target.roman)
        assertEquals(null, target.segmentIndex)

        session.setPersonalWords("meyli\tម៉ីលិ")
        val state = session.finishSpell(target, "ម៉ីលិ")

        assertEquals("ម៉ីលិ", state.commitText)
    }

    @Test
    fun spellTargetIsNullWhenNotComposing() {
        val session = KhmerImeSession()
        session.focusIn()
        assertEquals(null, session.spellTarget())
    }

    @Test
    fun nextWordWrappersRoundTripLearnedPairs() {
        val session = KhmerImeSession()
        session.setLearnedWords("p\t<s>\tខ្ញុំ\t3\n")

        val row = session.nextWordRowForText("")
        assertEquals(NextWordKind.Start, row.kind)
        assertEquals("ខ្ញុំ", row.items.first().text)
        assertTrue(row.items.first().learned)

        val forgotten = session.forgetLearned("ខ្ញុំ")
        assertEquals(ForgottenPair("<s>", "ខ្ញុំ", 3), forgotten)
        assertTrue(session.takeLearnedChanged())
        assertEquals("", session.learnedWordsTsv())

        session.restoreLearned(forgotten!!)
        assertEquals("p\t<s>\tខ្ញុំ\t3\n", session.learnedWordsTsv())
        assertEquals(null, session.forgetLearned("not a learned word"))
    }
}
