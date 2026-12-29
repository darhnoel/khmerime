package com.khmerime.views

import org.junit.Assert.assertEquals
import org.junit.Test

class VoiceRecorderViewTest {
    @Test fun time_readsAsMinutesAndSeconds() {
        assertEquals("0:04", VoiceRecorderView.timeText(4))
        assertEquals("1:05", VoiceRecorderView.timeText(65))
        assertEquals("12:00", VoiceRecorderView.timeText(720))
    }
}
