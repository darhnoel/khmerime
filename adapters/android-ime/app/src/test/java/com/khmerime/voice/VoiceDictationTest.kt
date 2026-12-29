package com.khmerime.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceDictationTest {
    // A field with one composing run just before the caret, like a real editor.
    private class Field(var committed: String = "") : VoiceField {
        var composing = ""
        val text get() = committed + composing
        override fun compose(text: String) { composing = text }
        override fun commit(text: String) { committed += text; composing = "" }
        override fun finishComposing() { committed += composing; composing = "" }
        override fun textBeforeCursor(count: Int): String = text.takeLast(count)
        fun clear() { committed = ""; composing = "" }
    }

    private class Recognizer : VoiceRecognizer {
        val calls = mutableListOf<String>()
        override var listening = true
        override fun start() { calls += "start" }
        override fun settle() { calls += "settle" }
        override fun restart() { calls += "restart" }
        override fun stop() { calls += "stop" }
    }

    private val field = Field()
    private val recognizer = Recognizer()
    private var writable = true
    private var time = 0L
    private val active = mutableListOf<Boolean>()
    private val voice = VoiceDictation(recognizer, { field }, { writable }, { time }) { active += it }

    private fun speak() { voice.onLevel(0.001f); voice.onLevel(0.2f) }

    private fun type(text: String) = voice.beforeKey { field.commit(text) }

    @Test fun words_showUnderlinedAndFollowTheRecognizer() {
        voice.start()
        voice.onPartial("ថ្ងៃ")
        voice.onPartial("ថ្ងៃនេះ")
        assertEquals("ថ្ងៃនេះ", field.composing)
        assertEquals("", field.committed)
    }

    @Test fun stop_waitsForTheLastWordsThenEnds() {
        voice.start()
        voice.onPartial("ថ្ងៃ")
        voice.stop()
        assertTrue(voice.isActive)
        voice.onSettled("ថ្ងៃនេះ")
        assertEquals("ថ្ងៃនេះ", field.committed)
        assertFalse(voice.isActive)
        assertEquals(listOf("start", "settle", "stop"), recognizer.calls)
        assertEquals(listOf(true, false), active)
    }

    @Test fun stop_withNothingSaidEndsAtOnce() {
        voice.start()
        voice.stop()
        assertFalse(voice.isActive)
        assertEquals(listOf("start", "stop"), recognizer.calls)
    }

    @Test fun aKey_landsAfterTheWordsSaidBeforeIt() {
        voice.start()
        voice.onPartial("ទៅ")
        type("។")
        type("!")
        assertEquals("ទៅ", field.text)
        voice.onSettled("ទៅផ្ទះ")
        assertEquals("ទៅផ្ទះ។!", field.committed)
        assertTrue(voice.isActive)
        voice.onPartial("ខ្ញុំ")
        assertEquals("ទៅផ្ទះ។!ខ្ញុំ", field.text)
    }

    @Test fun aKey_waitsForSpeechThatHasNoTextYet() {
        voice.start()
        speak()
        type("។")
        assertEquals("", field.text)
        voice.onSettled("ទៅ")
        assertEquals("ទៅ។", field.committed)
    }

    @Test fun aKey_inSilenceRunsAtOnce() {
        voice.start()
        voice.onLevel(0.001f)
        type("a")
        assertEquals("a", field.committed)
        assertEquals(listOf("start"), recognizer.calls)
    }

    @Test fun keysRunAtOnceWhenVoiceIsOff() {
        type("a")
        assertEquals("a", field.committed)
    }

    @Test fun soundIsIgnoredWhileAWordIsTyped() {
        voice.start()
        voice.beforeKey { writable = false }
        assertFalse(recognizer.listening)
        voice.onPartial("ទៅ")
        assertEquals("", field.text)
        speak()
        type("b")
        assertEquals("b", field.committed)
        writable = true
        voice.onLevel(0.001f)
        assertTrue(recognizer.listening)
    }

    @Test fun holdOff_pausesListeningForAMoment() {
        voice.start()
        voice.beforeKey { voice.holdOff(700) }
        assertFalse(recognizer.listening)
        time = 701
        voice.onLevel(0f)
        assertTrue(recognizer.listening)
    }

    @Test fun cancel_removesTheWordsOfThisRecording() {
        field.committed = "សួស្តី"
        voice.start()
        voice.onPartial("ទៅ")
        voice.cancel()
        assertEquals("សួស្តី", field.text)
        assertFalse(voice.isActive)
    }

    @Test fun cancel_keepsWhatWasTyped() {
        voice.start()
        voice.onPartial("ទៅ")
        type("abc")
        voice.onSettled("ទៅ")
        voice.onPartial("ខ្ញុំ")
        voice.cancel()
        assertEquals("ទៅabc", field.text)
    }

    @Test fun aClearedField_doesNotGetTheOldWordsAgain() {
        voice.start()
        voice.onPartial("ទៅផ្ទះ")
        field.clear()
        voice.fieldChanged()
        assertEquals(listOf("start", "restart"), recognizer.calls)
        voice.onPartial("ខ្ញុំ")
        assertEquals("ខ្ញុំ", field.text)
    }

    @Test fun ourOwnText_isNoFieldChange() {
        voice.start()
        voice.onPartial("ទៅផ្ទះ")
        voice.fieldChanged()
        assertEquals(listOf("start"), recognizer.calls)
    }

    @Test fun aFieldChange_runsTheKeysThatWaited() {
        voice.start()
        voice.onPartial("ទៅ")
        type("a")
        field.clear()
        voice.fieldChanged()
        assertEquals("a", field.committed)
    }

    @Test fun abandon_keepsTheWordsOnScreen() {
        voice.start()
        voice.onPartial("ទៅ")
        voice.abandon()
        assertEquals("ទៅ", field.committed)
        assertFalse(voice.isActive)
    }

    @Test fun englishWords_getASpaceBetweenThem() {
        field.committed = "hello"
        voice.start()
        voice.onPartial("world")
        assertEquals("hello world", field.text)
        voice.beforeKey { field.commit(",") }
        voice.onSettled("world")
        voice.onPartial("ok")
        assertEquals("hello world, ok", field.text)
    }

    @Test fun khmerWords_getNoSpace() {
        field.committed = "ខ្ញុំ"
        voice.start()
        voice.onPartial("ទៅ")
        assertEquals("ខ្ញុំទៅ", field.text)
    }

    @Test fun aLongSilence_stopsTheMicrophone() {
        voice.start()
        voice.onPartial("ទៅ")
        time = 29_000
        voice.onLevel(0f)
        assertEquals(listOf("start"), recognizer.calls)
        time = 30_001
        voice.onLevel(0f)
        voice.onSettled("ទៅ")
        assertFalse(voice.isActive)
        assertEquals("ទៅ", field.committed)
    }

    @Test fun aFailure_endsVoiceAndRunsTheWaitingKeys() {
        voice.start()
        voice.onPartial("ទៅ")
        type("a")
        voice.onFailed()
        assertEquals("ទៅa", field.committed)
        assertFalse(voice.isActive)
    }
}
