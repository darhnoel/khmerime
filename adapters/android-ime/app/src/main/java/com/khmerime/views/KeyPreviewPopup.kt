package com.khmerime.views

import android.content.Context
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.widget.PopupWindow
import android.widget.TextView
import kotlin.math.roundToInt

// A non-touchable screen-space popup. Absolute placement avoids PopupWindow's
// anchor-relative auto-flip and lets top-row previews draw above the IME window.
class KeyPreviewPopup(context: Context) {

    private val density = context.resources.displayMetrics.density
    private val screenWidth = context.resources.displayMetrics.widthPixels.toFloat()
    private val anchorLocation = IntArray(2)
    private val rootLocation = IntArray(2)
    private val sourceRect = Rect()
    // iOS KeyPreviewPopupView: pressed-key fill with the key rim; corners follow
    // the key shape (22% of the height), set per show() once the size is known.
    private val bubble = GradientDrawable()
    private val label = TextView(context).apply {
        gravity = Gravity.CENTER
        textSize = GlassColorSpec.keyPreviewLabelSizeSp()
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        setTextColor(GlassColorSpec.keyTextColor(isDark(context)))
        background = bubble.apply {
            setColor(GlassColorSpec.keyPreviewBackground(isDark(context)))
            setStroke(
                density.roundToInt().coerceAtLeast(1),
                GlassColorSpec.borderColor(isDark(context)),
            )
        }
    }
    private val window = PopupWindow(label, 0, 0, false).apply {
        isTouchable = false
        isOutsideTouchable = false
        isClippingEnabled = false
        setIsLaidOutInScreen(true)
        inputMethodMode = PopupWindow.INPUT_METHOD_NOT_NEEDED
        elevation = 6f * density
        // No window enter/exit/move animation: the preview must sit on the
        // pressed key the instant it appears.
        animationStyle = 0
    }

    private val owner = PreviewOwner<GlassKeyView>()

    fun show(anchor: GlassKeyView, text: String) {
        val root = anchor.rootView
        if (anchor.width <= 0 || anchor.height <= 0 || root.width <= 0) return
        owner.claim(anchor)

        anchor.copyVisualBounds(sourceRect)
        anchor.getLocationOnScreen(anchorLocation)
        root.getLocationOnScreen(rootLocation)
        val sourceInIme = PopupRect(
            left = anchorLocation[0] - rootLocation[0] + sourceRect.left.toFloat(),
            top = anchorLocation[1] - rootLocation[1] + sourceRect.top.toFloat(),
            right = anchorLocation[0] - rootLocation[0] + sourceRect.right.toFloat(),
            bottom = anchorLocation[1] - rootLocation[1] + sourceRect.bottom.toFloat(),
        )
        val frame = absoluteKeyPreviewPopupFrame(
            sourceInIme = sourceInIme,
            imeLeftOnScreen = rootLocation[0].toFloat(),
            imeTopOnScreen = rootLocation[1].toFloat(),
            screenWidth = screenWidth,
        )

        label.animate().cancel()
        label.alpha = 1f
        label.text = text
        val x = frame.left.roundToInt()
        val y = frame.top.roundToInt()
        val width = frame.width.roundToInt()
        val height = frame.height.roundToInt()
        // A fast second key lands while the first preview is still fading out.
        // Moving that open window with update() made the system animate it from
        // the old key to the new one (m → e looked like the bubble sliding over),
        // so replace it in place instead of moving it.
        bubble.cornerRadius = GlassColorSpec.keyCornerRadius(height.toFloat())
        if (window.isShowing) window.dismiss()
        window.width = width
        window.height = height
        window.showAtLocation(root, Gravity.TOP or Gravity.START, x, y)
    }

    // Only the key that opened the preview may hide it: with overlapping taps,
    // lifting the older key must not close the newer key's preview.
    fun hide(anchor: GlassKeyView) {
        if (!owner.release(anchor)) return
        if (!window.isShowing) return
        label.animate().cancel()
        label.animate().alpha(0f).setDuration(HIDE_FADE_MS).withEndAction {
            if (label.alpha == 0f) window.dismiss()
        }.start()
    }

    fun hideImmediately() {
        label.animate().cancel()
        window.dismiss()
    }

    private fun isDark(context: Context): Boolean =
        (context.resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES

    private companion object {
        const val HIDE_FADE_MS = 45L
    }
}
