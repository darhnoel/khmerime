package com.khmerime.voice

import android.view.inputmethod.InputConnection

class InputConnectionVoiceField(private val ic: InputConnection) : VoiceField {
    override fun compose(text: String) {
        ic.setComposingText(text, 1)
    }

    override fun commit(text: String) {
        ic.commitText(text, 1)
    }

    override fun finishComposing() {
        ic.finishComposingText()
    }

    override fun textBeforeCursor(count: Int): String? = ic.getTextBeforeCursor(count, 0)?.toString()
}
