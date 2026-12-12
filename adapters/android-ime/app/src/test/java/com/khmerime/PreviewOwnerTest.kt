package com.khmerime

import com.khmerime.views.PreviewOwner
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PreviewOwnerTest {
    @Test
    fun releasingAnOlderKeyLeavesTheNewerPreviewUp() {
        // Fast typing: e goes down before m comes up. Lifting m must not hide e.
        val owner = PreviewOwner<String>()
        owner.claim("m")
        owner.claim("e")
        assertFalse(owner.release("m"))
        assertTrue(owner.release("e"))
    }

    @Test
    fun releasingTheOwnerHidesOnce() {
        val owner = PreviewOwner<String>()
        owner.claim("m")
        assertTrue(owner.release("m"))
        assertFalse(owner.release("m"))
    }
}
