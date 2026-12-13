package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import com.khmerime.R
import com.khmerime.input.KhmerSpellEditor
import com.khmerime.input.SpellKey
import com.khmerime.input.SpellSnapshot
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.SpellKeyRowSpec

// SpellKeyAreaView
// ================
// The alphabet-order spelling keyboard that takes the key layer's place while spelling a
// personal word: a tab row (ក ខ គ | ា ិ ់ | ឥ ១ ។, or the parts of the selected syllable),
// then the selected tab's key rows. No space key and no key preview popup: it draws only inside
// its own area.
class SpellKeyAreaView(context: Context) : LinearLayout(context) {

    var onTab: ((Int) -> Unit)? = null
    var onPart: ((Int) -> Unit)? = null
    var onText: ((String) -> Unit)? = null
    var onCoeng: (() -> Unit)? = null
    var onBackspace: (() -> Unit)? = null

    private val tabLabels = listOf(
        context.getString(R.string.spell_tab_consonants),
        context.getString(R.string.spell_tab_vowels),
        context.getString(R.string.spell_tab_others),
    )
    private val tabRow = LinearLayout(context).apply { orientation = HORIZONTAL }
    private val keyRows = LinearLayout(context).apply { orientation = VERTICAL }

    // The (tab, armed) the key rows were built for; rows rebuild only when it changes.
    private var builtFor: Pair<Int, Boolean>? = null

    init {
        orientation = VERTICAL
        addView(tabRow, LayoutParams(LayoutParams.MATCH_PARENT, 0, 0.8f))
        addView(keyRows, LayoutParams(LayoutParams.MATCH_PARENT, 0, 4f))
    }

    fun render(snapshot: SpellSnapshot) {
        renderTabRow(snapshot)
        val key = snapshot.tab to snapshot.coengArmed
        if (key != builtFor) {
            builtFor = key
            renderKeyRows(snapshot.tab, snapshot.coengArmed)
        }
    }

    private fun renderTabRow(snapshot: SpellSnapshot) {
        tabRow.removeAllViews()
        if (snapshot.selectedSyllable != null && snapshot.parts.isNotEmpty()) {
            // Parts of the selected syllable, left-aligned, one vowel-key wide each.
            snapshot.parts.forEachIndexed { index, part ->
                val look = if (index == snapshot.selectedPart) SpellKeyView.Look.Accent else SpellKeyView.Look.Tab
                tabRow.addView(
                    SpellKeyView(context, SpellKeyRowSpec.keyLabel(part, coengArmed = false), look) {
                        onPart?.invoke(index)
                    },
                    LayoutParams(0, LayoutParams.MATCH_PARENT, 1f),
                )
            }
            val rest = (PART_SLOTS - snapshot.parts.size).coerceAtLeast(0)
            if (rest > 0) tabRow.addView(View(context), LayoutParams(0, LayoutParams.MATCH_PARENT, rest.toFloat()))
            return
        }
        tabLabels.forEachIndexed { index, label ->
            val look = if (index == snapshot.tab) SpellKeyView.Look.TabSelected else SpellKeyView.Look.Tab
            tabRow.addView(
                SpellKeyView(context, label, look, textSp = 15f) { onTab?.invoke(index) },
                LayoutParams(0, LayoutParams.MATCH_PARENT, 1f),
            )
        }
    }

    private fun renderKeyRows(tab: Int, coengArmed: Boolean) {
        keyRows.removeAllViews()
        KhmerSpellEditor.layout(tab).forEach { keys ->
            val row = SpellKeyRow(context, keys)
            keys.forEach { key -> row.addView(keyView(key, coengArmed)) }
            keyRows.addView(row, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        }
    }

    private fun keyView(key: SpellKey, coengArmed: Boolean): View = when (key.kind) {
        "backspace" -> BackspaceKeyView(context, KeyboardKey("⌫", KeyboardKeyAction.Backspace)).apply {
            onTap = { onBackspace?.invoke() }
            onHoldFire = { onBackspace?.invoke() }
        }
        "coeng" -> SpellKeyView(
            context,
            SpellKeyRowSpec.keyLabel("្", coengArmed = false),
            if (coengArmed) SpellKeyView.Look.Accent else SpellKeyView.Look.Plain,
        ) { onCoeng?.invoke() }
        else -> {
            val text = key.text.orEmpty()
            val inert = SpellKeyRowSpec.isInert(text, coengArmed)
            SpellKeyView(
                context,
                SpellKeyRowSpec.keyLabel(text, coengArmed),
                if (inert) SpellKeyView.Look.Dimmed else SpellKeyView.Look.Plain,
            ) { if (!inert) onText?.invoke(text) }
        }
    }

    private companion object {
        const val PART_SLOTS = 8
    }
}

// One row of spelling keys, each as wide as its columns (SpellKeyRowSpec.columnWidths).
private class SpellKeyRow(context: Context, private val keys: List<SpellKey>) : ViewGroup(context) {

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val height = MeasureSpec.getSize(heightMeasureSpec)
        val widths = SpellKeyRowSpec.columnWidths(keys, width)
        for (i in 0 until childCount) {
            getChildAt(i).measure(
                MeasureSpec.makeMeasureSpec(widths.getOrElse(i) { 0 }, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
            )
        }
        setMeasuredDimension(width, height)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        var x = 0
        for (i in 0 until childCount) {
            val child = getChildAt(i)
            child.layout(x, 0, x + child.measuredWidth, b - t)
            x += child.measuredWidth
        }
    }
}

// A glass keycap with a Khmer label, drawn like GlassKeyView. The tab row uses the same view as
// rounded pills.
class SpellKeyView(
    context: Context,
    private val label: String,
    private val look: Look,
    textSp: Float = 20f,
    private val onClick: () -> Unit,
) : View(context) {

    enum class Look { Plain, Dimmed, Accent, Tab, TabSelected }

    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, textSp, resources.displayMetrics)
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
    }
    private val rect = RectF()
    private val inset = 2.5f * resources.displayMetrics.density
    private var held = false

    init {
        contentDescription = label
    }

    override fun onDraw(canvas: Canvas) {
        val dark = isKeyboardDark(context, resources.configuration)
        rect.set(inset, inset, width - inset, height - inset)
        val radius = if (look == Look.Tab || look == Look.TabSelected) rect.height() / 2f
                     else GlassColorSpec.keyCornerRadius(rect.height())
        fillPaint.color = when {
            held && look != Look.Dimmed -> GlassColorSpec.pressedBackground(dark)
            look == Look.Accent -> ACCENT_FILL
            look == Look.TabSelected -> GlassColorSpec.pressedBackground(dark)
            look == Look.Tab -> GlassColorSpec.backgroundColor(dark) and 0x00FFFFFF or (0x55 shl 24)
            else -> GlassColorSpec.backgroundColor(dark)
        }
        canvas.drawRoundRect(rect, radius, radius, fillPaint)
        if (look == Look.Plain || look == Look.Dimmed) {
            borderPaint.color = GlassColorSpec.borderColor(dark)
            canvas.drawRoundRect(rect, radius, radius, borderPaint)
        }
        textPaint.color = when (look) {
            Look.Accent -> 0xFF111111.toInt()
            Look.Tab -> if (dark) 0xFFAAAAAA.toInt() else 0xFF666666.toInt()
            else -> GlassColorSpec.keyTextColor(dark)
        }
        if (look == Look.Dimmed) textPaint.alpha = 70
        canvas.drawText(label, width / 2f, height / 2f - (textPaint.descent() + textPaint.ascent()) / 2f, textPaint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (look != Look.Dimmed) performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                held = true
                invalidate()
                return true
            }
            MotionEvent.ACTION_UP -> {
                held = false
                invalidate()
                if (event.x in 0f..width.toFloat() && event.y in 0f..height.toFloat()) onClick()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                held = false
                invalidate()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private companion object {
        // The mockup's blue for the subscript toggle and the selected part.
        const val ACCENT_FILL = 0xFF7BAAF7.toInt()
    }
}
