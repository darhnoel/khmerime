package com.khmerime.voice

import kotlin.math.log10

// Loudness
// ========
// How far a block of sound stands out from the room. Microphones differ a thousandfold in how
// loud speech comes out, so the quietest block of the last seconds is the measure, not a fixed level.

class Loudness {
    private val recent = ArrayDeque<Float>()

    // Bar height for the sound wave, FLAT..1.
    var height = FLAT
        private set
    var isSpeech = false
        private set

    fun add(level: Float) {
        val l = maxOf(level, QUIETEST)
        recent.addLast(l)
        if (recent.size > WINDOW) recent.removeFirst()
        val decibels = 20 * log10(l / recent.min())
        isSpeech = decibels > SPEECH_DB
        height = (decibels / FULL_DB).coerceIn(FLAT, 1f)
    }

    fun clear() {
        recent.clear()
        height = FLAT
        isSpeech = false
    }

    companion object {
        const val FLAT = 0.1f
        private const val QUIETEST = 0.0001f
        private const val WINDOW = 50 // 2.5 s of 50 ms blocks
        private const val SPEECH_DB = 10f
        private const val FULL_DB = 35f
    }
}
