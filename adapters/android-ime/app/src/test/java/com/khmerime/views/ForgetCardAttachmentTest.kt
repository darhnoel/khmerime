package com.khmerime.views

import com.khmerime.input.Cancellable
import com.khmerime.input.ForgetFlow
import com.khmerime.input.ForgetUi
import com.khmerime.input.NextWordItem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class ForgetCardAttachmentTest {
    @Test
    fun closingTheCard_keepsTheRowForTheNotice() {
        val attachment = ForgetCardAttachment<String>()
        attachment.attach(anchor = "word", row = "row")

        attachment.closeCard()

        assertNull(attachment.anchor)
        assertEquals("row", attachment.row)
    }

    // Stands in for ForgetCardView: the card needs the anchor, the notice needs the row, and the
    // card's hide() releases through the attachment.
    private class Surface {
        val attachment = ForgetCardAttachment<String>()
        val drawn = mutableListOf<String>()

        fun show(ui: ForgetUi) {
            when (ui) {
                ForgetUi.Hidden -> attachment.closeCard()
                is ForgetUi.Card -> if (attachment.anchor != null) drawn.add("card")
                is ForgetUi.Notice -> if (attachment.row != null) drawn.add("notice")
            }
        }
    }

    @Test
    fun noticeFollowingACard_draws() {
        val surface = Surface()
        val flow = ForgetFlow(
            schedule = { _, _ -> Cancellable { } },
            forget = { _, done -> done({}) },
            context = { "ខ្ញុំ" },
            onChange = surface::show,
        )
        surface.attachment.attach(anchor = "word", row = "row")
        flow.longPress(NextWordItem("ទៅ", learned = true))
        assertEquals(listOf("card"), surface.drawn)

        flow.confirm()

        assertEquals(listOf("card", "notice"), surface.drawn)
        assertNotNull(surface.attachment.row)
    }

    // A learned next word sits in the candidate row now, so the row the card attaches with is the
    // candidate row: the Undo notice that follows a forget draws over it.
    @Test
    fun noticeFollowingANextWordCard_drawsOverTheCandidateRow() {
        val surface = Surface()
        val flow = ForgetFlow(
            schedule = { _, _ -> Cancellable { } },
            forget = { _, done -> done({}) },
            context = { "ខ្ញុំ" },
            onChange = surface::show,
        )
        surface.attachment.attach(anchor = "nextWordChip", row = "candidateRow")
        flow.longPress(NextWordItem("ទៅ", learned = true))

        flow.confirm()

        assertEquals(listOf("card", "notice"), surface.drawn)
        assertEquals("candidateRow", surface.attachment.row)
    }
}
