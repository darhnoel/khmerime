package com.khmerime.views

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.util.AttributeSet
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.khmerime.R
import com.khmerime.voice.Loudness

// VoiceRecorderView
// =================
// Takes the tool pill's place while the microphone is on: ✕, the sound wave, the time and the
// stop button, in the pill's own shape and the keyboard's greys. Both buttons look small and
// keep a full 48 dp touch area.

class VoiceRecorderView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : LinearLayout(context, attrs) {

    var onCancel: () -> Unit = {}
    var onStop: () -> Unit = {}

    private var isDark = isKeyboardDark(context, resources.configuration)
    private val cancel = button(R.string.voice_cancel) { onCancel() }
    private val wave = WaveView(context)
    private val time = TextView(context)
    private val stop = button(R.string.voice_stop) { onStop() }
    private var shownSeconds = -1L

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        // The phone stays awake while someone speaks.
        keepScreenOn = true
        cancel.setImageResource(R.drawable.ic_voice_discard)
        time.textSize = 14f
        time.fontFeatureSettings = "tnum"
        time.gravity = Gravity.CENTER
        addView(cancel, LayoutParams(BUTTON.dp, BUTTON.dp))
        addView(wave, LayoutParams(0, WAVE_HEIGHT.dp, 1f))
        addView(time, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).also {
            it.marginStart = 12.dp
            it.marginEnd = 6.dp
        })
        addView(stop, LayoutParams(BUTTON.dp, BUTTON.dp))
        style()
        setElapsed(0)
    }

    fun setElapsed(ms: Long) {
        val seconds = ms / 1000
        if (seconds == shownSeconds) return
        shownSeconds = seconds
        time.text = timeText(seconds)
    }

    // `height` is 0..1 of the wave (Loudness.height).
    fun addBar(height: Float) = wave.add(height)

    fun reset() {
        wave.clear()
        setElapsed(0)
    }

    private fun button(label: Int, onTap: () -> Unit) = ImageView(context).apply {
        scaleType = ImageView.ScaleType.CENTER
        contentDescription = context.getString(label)
        isClickable = true
        setOnClickListener {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onTap()
        }
    }

    private fun style() {
        val accent = GlassColorSpec.voiceAccent(isDark)
        background = GradientDrawable().apply {
            cornerRadius = BUTTON.dp / 2f
            setColor(GlassColorSpec.backgroundColor(isDark))
            setStroke((1.3f * resources.displayMetrics.density).toInt().coerceAtLeast(1), accent)
        }
        cancel.imageTintList = ColorStateList.valueOf(GlassColorSpec.keyTextColor(isDark))
        time.setTextColor(GlassColorSpec.keyTextColor(isDark))
        wave.setColor(accent)
        val disc = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(accent) }
        val square = GradientDrawable().apply { cornerRadius = 2.dp.toFloat(); setColor(GlassColorSpec.voiceStopMark(isDark)) }
        stop.setImageDrawable(
            LayerDrawable(arrayOf(disc, square)).apply {
                setLayerSize(0, STOP_DISC.dp, STOP_DISC.dp)
                setLayerSize(1, STOP_SQUARE.dp, STOP_SQUARE.dp)
                setLayerGravity(1, Gravity.CENTER)
            },
        )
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
        const val BUTTON = 48
        const val WAVE_HEIGHT = 30
        const val STOP_DISC = 34
        const val STOP_SQUARE = 11

        fun timeText(seconds: Long): String = "%d:%02d".format(java.util.Locale.ROOT, seconds / 60, seconds % 60)
    }

    // The newest sound at the right, moving left.
    private class WaveView(context: Context) : View(context) {
        private val density = resources.displayMetrics.density
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val bars = ArrayDeque<Float>()
        private val pitch = 6f * density
        private val bar = 3f * density

        fun setColor(color: Int) {
            paint.color = color
            invalidate()
        }

        fun add(height: Float) {
            bars.addLast(height)
            while (bars.size > MAX_BARS) bars.removeFirst()
            invalidate()
        }

        fun clear() {
            bars.clear()
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            val count = (width / pitch).toInt()
            for (i in 0 until count) {
                val h = maxOf(bar, (bars.getOrNull(bars.size - 1 - i) ?: Loudness.FLAT) * height)
                val x = width - bar - i * pitch
                canvas.drawRoundRect(x, (height - h) / 2f, x + bar, (height + h) / 2f, bar / 2f, bar / 2f, paint)
            }
        }

        private companion object {
            const val MAX_BARS = 200
        }
    }
}
