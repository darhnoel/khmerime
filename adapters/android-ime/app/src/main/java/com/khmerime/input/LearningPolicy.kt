package com.khmerime.input

import android.text.InputType
import android.view.inputmethod.EditorInfo

// LearningPolicy
// ==============
// Whether the keyboard may learn from what is typed into a field. Password fields hold secrets
// and a field that sets IME_FLAG_NO_PERSONALIZED_LEARNING asks keyboards to learn nothing.

object LearningPolicy {
    fun allowsLearning(inputType: Int, imeOptions: Int): Boolean {
        if (imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0) return false
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        return when (inputType and InputType.TYPE_MASK_CLASS) {
            InputType.TYPE_CLASS_TEXT ->
                variation != InputType.TYPE_TEXT_VARIATION_PASSWORD &&
                    variation != InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD &&
                    variation != InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
            InputType.TYPE_CLASS_NUMBER -> variation != InputType.TYPE_NUMBER_VARIATION_PASSWORD
            else -> true
        }
    }
}
