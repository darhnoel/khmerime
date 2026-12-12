package com.khmerime.views

import com.khmerime.input.KeyboardState
import com.khmerime.input.ShiftState
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardPresentationSpec
import com.khmerime.layout.KeyViewFactory
import android.content.Context
import android.view.View

class GlassKeyViewFactory(
    private val keyboardState: KeyboardState = KeyboardState.Qwerty,
    private val shift: ShiftState = ShiftState.Off,
) : KeyViewFactory {
    override fun makeKeyView(context: Context, key: KeyboardKey, onClick: () -> Unit): View {
        val isActive = KeyboardPresentationSpec.isKeyActive(key, keyboardState, shift)
        if (key.action == KeyboardKeyAction.Backspace) {
            return BackspaceKeyView(context = context, key = key, isActive = isActive).apply {
                onTap = onClick
            }
        }
        return GlassKeyView(context = context, key = key, isActive = isActive, onClick = onClick)
    }
}
