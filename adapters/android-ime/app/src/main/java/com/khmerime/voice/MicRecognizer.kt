package com.khmerime.voice

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Process
import android.util.Log
import java.util.concurrent.Executors
import kotlin.math.sqrt

// MicRecognizer
// =============
// The microphone and the speech engine. One thread per recording reads the microphone, so a slow
// step never loses sound; one worker thread owns the engine and takes sound and orders in the
// sequence they came. Results reach the listener on the main thread. The sound is never stored.

class MicRecognizer(
    private val engine: VoiceEngine,
    private val main: Handler,
) : VoiceRecognizer {

    interface Listener {
        fun onPartial(text: String)
        fun onSettled(text: String)

        // Loudness (RMS, full scale = 1) of each block, for the sound wave.
        fun onLevel(level: Float)
        fun onFailed()
    }

    var listener: Listener? = null

    @Volatile override var listening = true

    // Goes up when what was said so far no longer matters: older sound and results are dropped.
    @Volatile private var generation = 0
    @Volatile private var recording: Recording? = null
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "voice-engine").apply { isDaemon = true } }
    private val unload = Runnable { worker.execute { engine.unload() } }

    private class Recording {
        @Volatile var running = true
    }

    override fun start() {
        main.removeCallbacks(unload)
        generation++
        val r = Recording()
        recording = r
        onEngine(r) {
            engine.load()
            engine.start()
        }
        Thread({ record(r) }, "voice-microphone").apply { isDaemon = true }.start()
    }

    override fun settle() {
        val r = recording ?: return
        val g = generation
        onEngine(r) {
            val text = engine.finish()
            engine.start()
            post(g) { onSettled(text) }
        }
    }

    override fun restart() {
        val r = recording ?: return
        generation++
        onEngine(r) { engine.start() }
    }

    override fun stop() {
        recording?.running = false
        recording = null
        generation++
        // The next recording starts faster while the engine is still loaded.
        main.removeCallbacks(unload)
        main.postDelayed(unload, UNLOAD_AFTER_MS)
    }

    // A recording that has ended gives the engine no more work.
    private fun onEngine(r: Recording, work: () -> Unit) = worker.execute {
        if (!r.running) return@execute
        try {
            work()
        } catch (e: Exception) {
            fail(r, e)
        }
    }

    private fun post(g: Int, event: Listener.() -> Unit) {
        main.post { if (g == generation) listener?.event() }
    }

    private fun fail(r: Recording, e: Exception) {
        Log.w(TAG, "voice typing stopped", e)
        main.post { if (recording === r) listener?.onFailed() }
    }

    // The keyboard asks for the permission before it starts a recording.
    @SuppressLint("MissingPermission")
    private fun record(r: Recording) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        var mic: AudioRecord? = null
        try {
            val smallest = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT)
            mic = AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_FLOAT, maxOf(smallest, RATE * Float.SIZE_BYTES),
            )
            check(mic.state == AudioRecord.STATE_INITIALIZED) { "the microphone did not open" }
            mic.startRecording()
            while (r.running) {
                val block = FloatArray(BLOCK)
                val n = mic.read(block, 0, block.size, AudioRecord.READ_BLOCKING)
                check(n >= 0) { "microphone error $n" }
                if (n == 0) continue
                val g = generation
                val level = rms(block, n)
                post(g) { onLevel(level) }
                if (!listening) continue
                onEngine(r) {
                    if (g != generation) return@onEngine
                    val text = engine.feed(block, n)
                    post(g) { onPartial(text) }
                }
            }
        } catch (e: Exception) {
            fail(r, e)
        } finally {
            mic?.release()
        }
    }

    private fun rms(block: FloatArray, n: Int): Float {
        var sum = 0f
        for (i in 0 until n) sum += block[i] * block[i]
        return sqrt(sum / n)
    }

    private companion object {
        const val TAG = "KhmerVoice"
        const val RATE = 16_000
        const val BLOCK = RATE / 20 // 50 ms
        const val UNLOAD_AFTER_MS = 60_000L
    }
}
