package com.khmerime

import android.text.InputType
import android.view.inputmethod.EditorInfo
import com.khmerime.input.LearningPolicy
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Fields that hold secrets, and fields that opt out of personalised learning, teach nothing.
class LearningPolicyTest {
    private val text = InputType.TYPE_CLASS_TEXT

    @Test
    fun plainText_allowsLearning() {
        assertTrue(LearningPolicy.allowsLearning(text, EditorInfo.IME_ACTION_DONE))
    }

    @Test
    fun textPassword_blocksLearning() {
        assertFalse(LearningPolicy.allowsLearning(text or InputType.TYPE_TEXT_VARIATION_PASSWORD, 0))
    }

    @Test
    fun visiblePassword_blocksLearning() {
        assertFalse(LearningPolicy.allowsLearning(text or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, 0))
    }

    @Test
    fun webPassword_blocksLearning() {
        assertFalse(LearningPolicy.allowsLearning(text or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD, 0))
    }

    @Test
    fun numberPassword_blocksLearning() {
        assertFalse(
            LearningPolicy.allowsLearning(
                InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD,
                0,
            ),
        )
    }

    @Test
    fun noPersonalizedLearningFlag_blocksLearning() {
        assertFalse(LearningPolicy.allowsLearning(text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING))
    }

    @Test
    fun otherVariationsAndFlagsStillLearn() {
        val email = text or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
        assertTrue(LearningPolicy.allowsLearning(text or InputType.TYPE_TEXT_FLAG_MULTI_LINE, EditorInfo.IME_FLAG_NO_FULLSCREEN))
        assertTrue(LearningPolicy.allowsLearning(email, 0))
    }

    @Test
    fun numberClassWithoutPasswordVariationLearns() {
        assertTrue(LearningPolicy.allowsLearning(InputType.TYPE_CLASS_NUMBER, 0))
    }
}
