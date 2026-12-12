package com.khmerime

import com.khmerime.views.GlassColorSpec
import org.junit.Assert.*
import org.junit.Test

class GlassColorSpecTest {

    private fun Int.alpha() = (this ushr 24) and 0xFF
    private fun Int.luminance() = ((this ushr 16) and 0xFF) + ((this ushr 8) and 0xFF) + (this and 0xFF)

    @Test
    fun backgroundColorIsTranslucentInLightMode() {
        val color = GlassColorSpec.backgroundColor(isDark = false)
        assertTrue(
            "light background must be translucent (alpha < 255), got alpha=${color.alpha()}",
            color.alpha() in 1..254,
        )
    }

    @Test
    fun backgroundColorIsTranslucentInDarkMode() {
        val color = GlassColorSpec.backgroundColor(isDark = true)
        assertTrue(
            "dark background must be translucent (alpha < 255), got alpha=${color.alpha()}",
            color.alpha() in 1..254,
        )
    }

    @Test
    fun darkModeBackgroundIsDarkerThanLightMode() {
        val light = GlassColorSpec.backgroundColor(isDark = false)
        val dark = GlassColorSpec.backgroundColor(isDark = true)
        assertTrue(
            "dark background RGB sum must be less than light; light=${light.luminance()} dark=${dark.luminance()}",
            dark.luminance() < light.luminance(),
        )
    }

    @Test
    fun borderColorIsTranslucent() {
        val color = GlassColorSpec.borderColor(isDark = false)
        assertTrue(
            "border must be translucent (alpha < 255), got alpha=${color.alpha()}",
            color.alpha() in 1..254,
        )
    }

    @Test
    fun blurRadiusScalesWithDensity() {
        val radius1x = GlassColorSpec.blurRadiusPx(density = 1f)
        val radius2x = GlassColorSpec.blurRadiusPx(density = 2f)
        assertEquals(
            "blur radius must scale linearly with density",
            radius2x, radius1x * 2f, 0.01f,
        )
    }

    @Test
    fun blurRadiusIsPositive() {
        assertTrue(
            "blur radius must be > 0",
            GlassColorSpec.blurRadiusPx(density = 1f) > 0f,
        )
    }

    @Test
    fun toggleActiveBackgroundIsLighterThanRegularInDarkMode() {
        val regular = GlassColorSpec.backgroundColor(isDark = true)
        val active = GlassColorSpec.toggleActiveBackground(isDark = true)
        assertTrue(
            "active toggle must be lighter than regular key; regular=${regular.luminance()} active=${active.luminance()}",
            active.luminance() > regular.luminance(),
        )
    }

    @Test
    fun toggleActiveBackgroundIsHighlyOpaque() {
        val active = GlassColorSpec.toggleActiveBackground(isDark = true)
        assertTrue(
            "active toggle fill must be near-opaque (alpha >= 230), got ${active.alpha()}",
            active.alpha() >= 230,
        )
    }

    @Test
    fun toggleActiveTextColorIsDark() {
        val textColor = GlassColorSpec.toggleActiveTextColor()
        assertTrue(
            "active toggle text must be dark (luminance < 100), got ${textColor.luminance()}",
            textColor.luminance() < 100,
        )
    }

    // ── iOS glass parity ──────────────────────────────────────────────────────

    private fun argb(a: Int, r: Int, g: Int, b: Int) =
        (a shl 24) or (r shl 16) or (g shl 8) or b

    @Test
    fun keyFillIsSeeThroughGlassInBothModes() {
        // iOS keys are a clear button over the ultra-thin blur material; a fill
        // above ~2/3 opacity reads as a solid key, not glass.
        for (dark in listOf(false, true)) {
            val alpha = GlassColorSpec.backgroundColor(dark).alpha()
            assertTrue("key fill must be see-through (alpha <= 170), dark=$dark alpha=$alpha", alpha <= 170)
        }
    }

    @Test
    fun keyboardBackdropTintsTheBlurWithoutHidingIt() {
        for (dark in listOf(false, true)) {
            val alpha = GlassColorSpec.keyboardBackground(dark).alpha()
            assertTrue("backdrop must be translucent, dark=$dark alpha=$alpha", alpha in 1..254)
        }
    }

    @Test
    fun keyboardBackdropIsDarkerInDarkMode() {
        assertTrue(
            GlassColorSpec.keyboardBackground(true).luminance() <
                GlassColorSpec.keyboardBackground(false).luminance(),
        )
    }

    @Test
    fun keyboardBackdropIsNeutral() {
        // Fitted to the iOS 27 keyboard on an iPhone SE over the same stripes:
        // the backdrop tint carries no hue of its own; the color is the app's.
        for (dark in listOf(false, true)) {
            val c = GlassColorSpec.keyboardBackground(dark)
            val r = (c ushr 16) and 0xFF; val g = (c ushr 8) and 0xFF; val b = c and 0xFF
            assertTrue("backdrop tint must be near-neutral, dark=$dark rgb=($r,$g,$b)", maxOf(r, g, b) - minOf(r, g, b) <= 12)
        }
    }

    @Test
    fun darkKeysAreSmokyNotLighterThanBackdropTint() {
        // iOS dark keys sit at the backdrop's brightness (smoky glass), not as
        // light-grey tiles: keep the dark key fill dark.
        val key = GlassColorSpec.backgroundColor(isDark = true)
        assertTrue("dark key fill must stay dark, rgb sum=${key.luminance()}", key.luminance() < 3 * 80)
    }

    @Test
    fun pressedBackgroundMatchesIos() {
        assertEquals(argb(235, 200, 205, 215), GlassColorSpec.pressedBackground(false))
        assertEquals(argb(230, 140, 140, 155), GlassColorSpec.pressedBackground(true))
    }

    @Test
    fun pressedKeyIsMoreOpaqueThanResting() {
        for (dark in listOf(false, true)) {
            assertTrue(
                GlassColorSpec.pressedBackground(dark).alpha() > GlassColorSpec.backgroundColor(dark).alpha(),
            )
        }
    }

    @Test
    fun borderMatchesIos() {
        assertEquals(argb(40, 0, 0, 0), GlassColorSpec.borderColor(false))
        assertEquals(argb(60, 255, 255, 255), GlassColorSpec.borderColor(true))
    }

    @Test
    fun keyLabelSizesMatchIos() {
        // iOS: letter keys 17pt, multi-character labels (123, space, En) 13pt.
        assertEquals(17f, GlassColorSpec.keyLabelSizeSp("q"), 0f)
        assertEquals(13f, GlassColorSpec.keyLabelSizeSp("space"), 0f)
    }

    @Test
    fun lightModeKeyTextIsBlackLikeIosLabel() {
        assertEquals(0xFF000000.toInt(), GlassColorSpec.keyTextColor(isDark = false))
        assertEquals(0xFFFFFFFF.toInt(), GlassColorSpec.keyTextColor(isDark = true))
    }

    @Test
    fun keyPreviewPopupIsOpaqueVersionOfPressedFill() {
        // iOS blurs under the preview; an Android PopupWindow cannot, so the
        // preview goes solid or the keys behind show through its label.
        for (dark in listOf(false, true)) {
            val popup = GlassColorSpec.keyPreviewBackground(dark)
            assertEquals(255, popup.alpha())
            assertEquals(GlassColorSpec.pressedBackground(dark) and 0xFFFFFF, popup and 0xFFFFFF)
        }
    }

    @Test
    fun cornerRadiusIsIosRatioOfHeight() {
        // iOS GlassColorSpec.keyCornerRadius: height * 0.22, for keys and the preview.
        assertEquals(22f, GlassColorSpec.keyCornerRadius(100f), 0.001f)
    }

    @Test
    fun keyPreviewLabelMatchesIos() {
        // iOS KeyPreviewPopupView: 28pt medium.
        assertEquals(28f, GlassColorSpec.keyPreviewLabelSizeSp(), 0f)
    }
}
