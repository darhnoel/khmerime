package com.khmerime.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LoudnessTest {
    private val loudness = Loudness()
    private fun add(level: Float, times: Int = 1) = repeat(times) { loudness.add(level) }

    @Test fun steadyNoise_isNoSpeech() {
        for (noise in listOf(0f, 0.0003f, 0.02f)) {
            add(noise, 60)
            assertFalse("noise $noise", loudness.isSpeech)
            assertEquals(Loudness.FLAT, loudness.height, 0f)
        }
    }

    @Test fun speech_standsOutFromTheRoom_quietOrLoudMicrophone() {
        for (scale in listOf(1f, 40f)) {
            add(0.0002f * scale, 60)
            add(0.0015f * scale)
            assertTrue("scale $scale", loudness.isSpeech)
            assertTrue(loudness.height > 0.4f)
        }
    }

    @Test fun height_staysInsideTheRow() {
        add(0f, 10)
        add(1f)
        assertEquals(1f, loudness.height, 0f)
    }
}
