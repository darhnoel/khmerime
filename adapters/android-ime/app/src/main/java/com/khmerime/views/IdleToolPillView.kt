package com.khmerime.views

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.drawable.GradientDrawable
import android.util.AttributeSet
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import com.khmerime.R
import com.khmerime.input.KeyboardAppearance
import com.khmerime.layout.IdleTool
import com.khmerime.layout.IdleToolIcon
import com.khmerime.layout.IdleToolSpec
import com.khmerime.voice.VoiceSupport

// IdleToolPillView
// ================
// The idle tools as one centered pill (the key fill and rim) holding an icon segment per tool,
// thin dividers between: globe, appearance, settings, saved words. Row 1 shows it while the Khmer
// keyboard is idle; the English row shows it between words.

class IdleToolPillView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : LinearLayout(context, attrs) {

    private var isDark: Boolean = isKeyboardDark(context, resources.configuration)
    private val buttons = mutableListOf<ImageView>()
    private val dividers = mutableListOf<View>()
    private var appearance: KeyboardAppearance? = null
    private var onTap: (IdleTool) -> Unit = {}

    // Long-press on the globe: the system keyboard picker.
    var onGlobeLongPress: (() -> Unit)? = null

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
    }

    // `appearance` picks the ◐ tool's icon. Each segment is its own touch target with the
    // keyboard's tap haptic and press tint; `onTap` gets the tool. A pill that is already built
    // keeps its views (a finger down on a tool keeps its touch and press animation) and only
    // follows the new appearance and tap handler.
    fun show(appearance: KeyboardAppearance, onTap: (IdleTool) -> Unit) {
        visibility = VISIBLE
        this.onTap = onTap
        val tools = IdleToolSpec.tools(voice = VoiceSupport.installed != null)
        if (buttons.size == tools.size) {
            if (appearance != this.appearance) {
                tools.forEachIndexed { index, tool ->
                    if (tool == IdleTool.Appearance) {
                        buttons[index].setImageResource(drawableFor(IdleToolSpec.icon(tool, appearance)))
                    }
                }
                this.appearance = appearance
            }
            return
        }
        removeAllViews()
        buttons.clear()
        dividers.clear()
        this.appearance = appearance
        tools.forEachIndexed { index, tool ->
            if (index > 0) {
                val divider = View(context)
                dividers.add(divider)
                addView(divider, LayoutParams(1.dp.coerceAtLeast(1), DIVIDER_HEIGHT.dp))
            }
            val button = ImageView(context).apply {
                scaleType = ImageView.ScaleType.CENTER
                setImageResource(drawableFor(IdleToolSpec.icon(tool, appearance)))
                contentDescription = context.getString(IdleToolSpec.label(tool))
                isClickable = true
                setOnClickListener { this@IdleToolPillView.onTap(tool) }
                setOnTouchListener(::tapFeedback)
                if (tool == IdleTool.Globe) {
                    setOnLongClickListener { onGlobeLongPress?.invoke(); onGlobeLongPress != null }
                }
            }
            buttons.add(button)
            addView(button, LayoutParams(TOOL_WIDTH.dp, TOOL_HEIGHT.dp))
        }
        style()
    }

    fun hide() {
        visibility = GONE
    }

    private fun drawableFor(icon: IdleToolIcon): Int = when (icon) {
        IdleToolIcon.Globe -> R.drawable.ic_tip_globe
        IdleToolIcon.HalfCircle -> R.drawable.ic_tool_half_circle
        IdleToolIcon.Sun -> R.drawable.ic_tool_sun
        IdleToolIcon.Moon -> R.drawable.ic_tool_moon
        IdleToolIcon.Gear -> R.drawable.ic_tool_gear
        IdleToolIcon.Pencil -> R.drawable.ic_tool_pencil
        IdleToolIcon.Microphone -> R.drawable.ic_tool_microphone
    }

    // The pill's fill, rim, icon tint and dividers, in the keyboard's current theme.
    private fun style() {
        background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = TOOL_HEIGHT.dp / 2f
            setColor(GlassColorSpec.backgroundColor(isDark))
            setStroke(1.dp.coerceAtLeast(1), GlassColorSpec.borderColor(isDark))
        }
        val tint = ColorStateList.valueOf(GlassColorSpec.keyTextColor(isDark))
        buttons.forEach { it.imageTintList = tint }
        dividers.forEach { it.setBackgroundColor(GlassColorSpec.borderColor(isDark)) }
    }

    // Tap feedback for a tool segment: the keyboard tap haptic and a press tint.
    private fun tapFeedback(view: View, event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                view.animate().alpha(0.65f).setDuration(80).start()
            }
            MotionEvent.ACTION_UP,
            MotionEvent.ACTION_CANCEL ->
                view.animate().alpha(1f).setDuration(220).start()
        }
        return false
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val dark = isKeyboardDark(context, newConfig)
        if (dark == isDark) return
        isDark = dark
        style()
    }

    private val Int.dp: Int
        get() = (this * resources.displayMetrics.density).toInt()

    companion object {
        // One tool segment is 56 x 48 dp, so each stays a full touch target.
        const val TOOL_WIDTH = 56
        const val TOOL_HEIGHT = 48
        const val DIVIDER_HEIGHT = 22
    }
}
