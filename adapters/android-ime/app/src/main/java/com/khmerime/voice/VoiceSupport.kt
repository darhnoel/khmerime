package com.khmerime.voice

import android.app.Activity
import android.content.Context

// VoiceSupport
// ============
// The seam for voice typing. The keyboard has the microphone tool, the recorder and the text
// handling; a build that ships a speech engine installs it here at app launch. With nothing
// installed the keyboard has no microphone tool and asks for no permission.

// Turns 16 kHz mono sound into text. One worker thread makes every call.
interface VoiceEngine {
    // Called before each recording; cheap when already loaded.
    fun load()
    fun start()

    // Adds sound; the text since `start`.
    fun feed(samples: FloatArray, count: Int): String

    // No more sound for this stretch; its final text.
    fun finish(): String
    fun unload()
}

class VoiceSupport(
    val engine: (Context) -> VoiceEngine,
    // Asks for the microphone; a keyboard service cannot ask by itself.
    val permissionScreen: Class<out Activity>,
) {
    companion object {
        @Volatile var installed: VoiceSupport? = null
    }
}
