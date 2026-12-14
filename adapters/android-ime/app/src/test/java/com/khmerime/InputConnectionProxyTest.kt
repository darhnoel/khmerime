package com.khmerime

import android.view.KeyEvent
import android.view.inputmethod.InputConnection
import com.khmerime.input.InputConnectionProxy
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.SynchronousDispatcher
import org.junit.Assert.assertEquals
import org.junit.Test

// InputConnectionProxyTest
// ========================
// The proxy against a stub InputConnection whose field hides its extracted text.

class InputConnectionProxyTest {

    // An InputConnection that answers every call with its type's default and records the calls.
    // The text around the caret is `before` and `after`.
    private class StubConnection(val before: String? = null, val after: String? = null) {
        val calls = mutableListOf<String>()
        val connection: InputConnection = java.lang.reflect.Proxy.newProxyInstance(
            InputConnection::class.java.classLoader,
            arrayOf(InputConnection::class.java),
        ) { _, method, args ->
            calls.add(method.name + (args?.joinToString(",", "(", ")") ?: "()"))
            when {
                method.name == "getTextBeforeCursor" -> before
                method.name == "getTextAfterCursor" -> after
                else -> defaultFor(method.returnType)
            }
        } as InputConnection

        private fun defaultFor(type: Class<*>): Any? =
            when (type) {
                java.lang.Boolean.TYPE -> false
                java.lang.Integer.TYPE -> 0
                else -> null
            }
    }

    private fun proxyWithoutExtractedText(stub: StubConnection, keys: MutableList<Int>) =
        InputConnectionProxy(
            stub.connection,
            extractedText = { null },
            pressKey = { _, key -> keys.add(key) },
        )

    @Test
    fun aMultiStepMoveWithoutExtractedTextPressesOneArrowPerStep() {
        val stub = StubConnection()
        val keys = mutableListOf<Int>()
        val proxy = proxyWithoutExtractedText(stub, keys)

        proxy.moveCaret(3)

        assertEquals(List(3) { KeyEvent.KEYCODE_DPAD_RIGHT }, keys)
    }

    @Test
    fun aMultiStepMoveLeftWithoutExtractedTextPressesOneArrowPerStep() {
        val stub = StubConnection()
        val keys = mutableListOf<Int>()
        val proxy = proxyWithoutExtractedText(stub, keys)

        proxy.moveCaret(-2)

        assertEquals(List(2) { KeyEvent.KEYCODE_DPAD_LEFT }, keys)
    }

    // With nothing composed, one slide step crosses one Khmer cluster (ខ្ញុំ is 5 UTF-16 units).
    // The field moves one cluster per arrow, so the step is one press.
    @Test
    fun aSlideOverAKhmerClusterWithoutExtractedTextPressesOneArrow() {
        val stub = StubConnection(before = "ខ្ញុំ", after = "ខ្ញុំ")
        val keys = mutableListOf<Int>()
        val handler = KhmerInputHandler(proxyWithoutExtractedText(stub, keys), KhmerImeSession(), SynchronousDispatcher())

        handler.moveCursor(-1)
        handler.moveCursor(1)

        assertEquals(listOf(KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT), keys)
    }

    @Test
    fun deleteAroundIsOneCall() {
        val stub = StubConnection()
        val proxy = proxyWithoutExtractedText(stub, mutableListOf())

        proxy.deleteAround(2, 3)

        assertEquals(listOf("deleteSurroundingText(2,3)"), stub.calls)
    }
}
