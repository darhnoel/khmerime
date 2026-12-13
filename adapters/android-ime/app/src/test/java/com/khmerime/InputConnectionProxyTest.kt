package com.khmerime

import android.view.KeyEvent
import android.view.inputmethod.InputConnection
import com.khmerime.input.InputConnectionProxy
import org.junit.Assert.assertEquals
import org.junit.Test

// InputConnectionProxyTest
// ========================
// The proxy against a stub InputConnection whose field hides its extracted text.

class InputConnectionProxyTest {

    // An InputConnection that answers every call with its type's default and records the calls.
    private class StubConnection {
        val calls = mutableListOf<String>()
        val connection: InputConnection = java.lang.reflect.Proxy.newProxyInstance(
            InputConnection::class.java.classLoader,
            arrayOf(InputConnection::class.java),
        ) { _, method, args ->
            calls.add(method.name + (args?.joinToString(",", "(", ")") ?: "()"))
            when (method.returnType) {
                java.lang.Boolean.TYPE -> false
                java.lang.Integer.TYPE -> 0
                else -> null
            }
        } as InputConnection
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

    @Test
    fun deleteAroundIsOneCall() {
        val stub = StubConnection()
        val proxy = proxyWithoutExtractedText(stub, mutableListOf())

        proxy.deleteAround(2, 3)

        assertEquals(listOf("deleteSurroundingText(2,3)"), stub.calls)
    }
}
