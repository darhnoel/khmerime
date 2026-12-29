package com.khmerime.voice

// VoiceDictation
// ==============
// Puts spoken words into the app's field while the keyboard keeps working. Runs on the main thread.
//
// The words since the last settle are the field's composing text (the app underlines them), so
// they can still change as the recognizer hears more. A key first settles them: the recognizer
// finishes what was said before the key, the words are committed, and then the key runs. That
// keeps "speak, tap ។, speak" in order. While a word is being typed the sound is ignored.

interface VoiceField {
    fun compose(text: String)
    fun commit(text: String)
    fun finishComposing()

    // Up to `count` chars before the caret, or null when the field does not tell.
    fun textBeforeCursor(count: Int): String?
}

interface VoiceRecognizer {
    // False: the microphone stays on but the sound is dropped.
    var listening: Boolean
    fun start()

    // Finish what was said so far (VoiceDictation.onSettled) and listen on from an empty text.
    fun settle()

    // Forget what was said so far and listen on.
    fun restart()
    fun stop()
}

class VoiceDictation(
    private val recognizer: VoiceRecognizer,
    private val field: () -> VoiceField?,
    // False while the keyboard has its own word in the field.
    private val canWrite: () -> Boolean,
    private val now: () -> Long,
    private val onActiveChange: (Boolean) -> Unit,
) {
    var isActive = false
        private set
    val loudness = Loudness()
    val elapsedMs: Long get() = if (isActive) now() - startedAt else 0

    private var startedAt = 0L
    private var lastActivityAt = 0L
    private var holdUntil = 0L

    // The composing text in the field, and the char it follows.
    private var shown = ""
    private var before: Char? = null

    // Something was said since the last settle, maybe with no text yet.
    private var heard = false
    private var settling = false
    private val waiting = ArrayDeque<() -> Unit>()

    fun start() {
        if (isActive) return
        clear()
        isActive = true
        startedAt = now()
        lastActivityAt = startedAt
        holdUntil = 0
        recognizer.listening = true
        recognizer.start()
        onActiveChange(true)
    }

    // The words said before the tap still land.
    fun stop() = afterSettling { end() }

    // Voice typing makes way for something else that needs the rows or the field.
    fun stopThen(action: () -> Unit) {
        if (!isActive) return action()
        afterSettling {
            end()
            action()
        }
    }

    // ✕: takes back the underlined words, the ones said since the last key.
    fun cancel() {
        if (!isActive) return
        if (shown.isNotEmpty()) field()?.commit("")
        shown = ""
        end()
    }

    // The field or the keyboard is going away: the words on screen stay.
    fun abandon() {
        if (!isActive) return
        if (shown.isNotEmpty()) field()?.finishComposing()
        shown = ""
        waiting.clear()
        end()
    }

    // Every key goes through here.
    fun beforeKey(key: () -> Unit) {
        if (!isActive) return key()
        afterSettling {
            lastActivityAt = now()
            key()
        }
    }

    fun holdOff(ms: Long) {
        holdUntil = now() + ms
    }

    // The app changed the text or moved the caret. Words that are no longer before the caret are
    // done with: writing them again would bring back a message that was just sent.
    fun fieldChanged() {
        if (!isActive || shown.isEmpty()) return
        val f = field() ?: return
        val text = f.textBeforeCursor(shown.length) ?: return
        if (text.endsWith(shown)) return
        f.finishComposing()
        shown = ""
        heard = false
        recognizer.restart()
        runWaiting()
    }

    // ── From the recognizer ───────────────────────────────────────────────────

    fun onPartial(text: String) {
        if (!isActive || !canWrite()) return
        val next = joined(text)
        if (next == shown) return
        field()?.compose(next)
        shown = next
        lastActivityAt = now()
    }

    fun onSettled(text: String) {
        if (!isActive) return
        val last = joined(text)
        if (last.isNotEmpty() || shown.isNotEmpty()) field()?.commit(last)
        shown = ""
        runWaiting()
    }

    fun onLevel(level: Float) {
        if (!isActive) return
        loudness.add(level)
        followTyping()
        if (recognizer.listening && loudness.isSpeech) heard = true
        if (!settling && now() - lastActivityAt > SILENCE_LIMIT_MS) stop()
    }

    fun onFailed() {
        if (!isActive) return
        if (shown.isNotEmpty()) field()?.finishComposing()
        shown = ""
        end()
        runWaiting()
    }

    // ── Inside ────────────────────────────────────────────────────────────────

    private fun afterSettling(action: () -> Unit) {
        if (!isActive) return
        when {
            settling -> waiting += action
            !canWrite() || (shown.isEmpty() && !heard) -> {
                action()
                followTyping()
            }
            else -> {
                settling = true
                heard = false
                waiting += action
                recognizer.settle()
            }
        }
    }

    private fun runWaiting() {
        settling = false
        while (waiting.isNotEmpty()) waiting.removeFirst()()
        followTyping()
    }

    private fun followTyping() {
        if (isActive) recognizer.listening = canWrite() && now() >= holdUntil
    }

    private fun joined(text: String): String {
        if (text.isEmpty()) return ""
        if (shown.isEmpty()) before = field()?.textBeforeCursor(1)?.lastOrNull()
        return if (needsSpace(before, text.first())) " $text" else text
    }

    private fun end() {
        isActive = false
        recognizer.stop()
        onActiveChange(false)
    }

    private fun clear() {
        shown = ""
        heard = false
        settling = false
        waiting.clear()
        loudness.clear()
    }

    companion object {
        // With no new words and no key for this long, the microphone turns itself off.
        const val SILENCE_LIMIT_MS = 30_000L

        // Latin words need a space between them; Khmer does not.
        fun needsSpace(before: Char?, next: Char): Boolean =
            before != null && isLatin(next) && (isLatin(before) || before in ".,?!")

        private fun isLatin(c: Char) = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9'
    }
}
