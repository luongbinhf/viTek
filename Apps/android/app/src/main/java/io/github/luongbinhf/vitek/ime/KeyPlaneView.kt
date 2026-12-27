package io.github.luongbinhf.vitek.ime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import io.github.luongbinhf.vitek.core.TouchInputRouter
import kotlin.math.abs

/**
 * Custom Canvas 120Hz key plane with zero layout thrash, multi-touch rollover,
 * hold-backspace repeat, and foldable/tablet Split Layout support.
 */
class KeyPlaneView(
    context: Context,
    private val listener: KeyListener
) : View(context) {

    interface KeyListener {
        fun onCharacter(ch: Char)
        fun onBackspace()
        fun onEnter()
        fun onToggleLanguage()
        fun onMoveCursor(delta: Int)
    }

    private data class KeyRect(
        val id: String,
        val label: String,
        val rect: RectF,
        val isAccent: Boolean = false
    )

    private val router = TouchInputRouter()
    private val keys = mutableListOf<KeyRect>()
    private val keyPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
    }
    private val handler = Handler(Looper.getMainLooper())

    private var shifted = false
    private var symbolsMode = false
    private var vietnamese = true
    private var backspaceHeld = false
    private var spaceStartX = 0f
    private var spaceCursorMoved = false

    private val backspaceRepeat = object : Runnable {
        override fun run() {
            if (!backspaceHeld) return
            listener.onBackspace()
            handler.postDelayed(this, 55L)
        }
    }

    fun setVietnamese(enabled: Boolean) {
        vietnamese = enabled
        invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val density = resources.displayMetrics.density
        val height = (228f * density).toInt()
        setMeasuredDimension(width, height)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        rebuildLayout(w.toFloat(), h.toFloat())
    }

    private fun rebuildLayout(totalW: Float, totalH: Float) {
        keys.clear()
        val d = resources.displayMetrics.density
        val gap = 5f * d
        val padH = 4f * d
        val padV = 6f * d
        val rowCount = 4
        val rowH = (totalH - padV * 2 - gap * (rowCount - 1)) / rowCount
        // Foldable / tablet split gap when viewport >= 600dp
        val splitGap = if (totalW / d >= 600f) 56f * d else 0f

        val rows = if (symbolsMode) {
            listOf(
                listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0"),
                listOf("@", "#", "$", "_", "&", "-", "+", "(", ")", "/"),
                listOf("=\\<", "*", "\"", "'", ":", ";", "!", "?", "⌫")
            )
        } else {
            listOf(
                listOf("q", "w", "e", "r", "t", "y", "u", "i", "o", "p"),
                listOf("a", "s", "d", "f", "g", "h", "j", "k", "l"),
                listOf("⇧", "z", "x", "c", "v", "b", "n", "m", "⌫")
            )
        }

        for (r in rows.indices) {
            val row = rows[r]
            val y = padV + r * (rowH + gap)
            val usableW = totalW - padH * 2 - splitGap
            val unitW = (usableW - gap * (row.size - 1)) / row.size
            val mid = row.size / 2
            var x = padH
            for (c in row.indices) {
                if (splitGap > 0f && c == mid) {
                    x += splitGap
                }
                val raw = row[c]
                val label = if (!symbolsMode && shifted && raw.length == 1 && raw[0].isLetter()) {
                    raw.uppercase()
                } else {
                    raw
                }
                val isSpecial = raw in setOf("⇧", "⌫", "=\\<")
                keys += KeyRect(raw, label, RectF(x, y, x + unitW, y + rowH), isAccent = isSpecial)
                x += unitW + gap
            }
        }

        // Bottom row: 123/ABC, VI/EN, Space, ., Return
        val y4 = padV + 3 * (rowH + gap)
        val avail = totalW - padH * 2 - gap * 4
        val weights = floatArrayOf(1.4f, 1.3f, 4.7f, 1.1f, 1.5f)
        val totalWeight = weights.sum()
        val ids = arrayOf("MODE", "LANG", " ", ".", "↵")
        val labels = arrayOf(if (symbolsMode) "ABC" else "123", if (vietnamese) "VI" else "EN", "viTek", ".", "↵")
        var bx = padH
        for (i in ids.indices) {
            val kw = avail * (weights[i] / totalWeight)
            keys += KeyRect(ids[i], labels[i], RectF(bx, y4, bx + kw, y4 + rowH), isAccent = i != 2 && i != 3)
            bx += kw + gap
        }
    }

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.parseColor("#E9ECF2"))
        val d = resources.displayMetrics.density
        val radius = 8f * d
        val highlights = router.currentHighlights()
        textPaint.textSize = 18f * d

        for (k in keys) {
            val active = highlights.contains(k.id)
            keyPaint.color = when {
                active -> Color.parseColor("#38BDF8")
                k.id == "LANG" && vietnamese -> Color.parseColor("#0EA5E9")
                k.isAccent -> Color.parseColor("#CBD5E1")
                else -> Color.WHITE
            }
            canvas.drawRoundRect(k.rect, radius, radius, keyPaint)

            textPaint.color = if (active || (k.id == "LANG" && vietnamese)) Color.WHITE else Color.parseColor("#0F172A")
            val textY = k.rect.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f
            val shown = if (k.id == "LANG") { if (vietnamese) "VI" else "EN" } else k.label
            canvas.drawText(shown, k.rect.centerX(), textY, textPaint)
        }
    }

    private fun hitTest(x: Float, y: Float): KeyRect? {
        var best: KeyRect? = null
        var bestDist = Float.MAX_VALUE
        for (k in keys) {
            if (k.rect.contains(x, y)) return k
            val dx = (k.rect.centerX() - x)
            val dy = (k.rect.centerY() - y)
            val dist = dx * dx + dy * dy
            if (dist < bestDist) {
                bestDist = dist
                best = k
            }
        }
        return best
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val actionIndex = event.actionIndex
        val pointerId = event.getPointerId(actionIndex)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val hit = hitTest(event.getX(actionIndex), event.getY(actionIndex)) ?: return true
                router.pointerDown(pointerId, hit.id)
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                if (hit.id == "⌫") {
                    backspaceHeld = true
                    listener.onBackspace()
                    handler.postDelayed(backspaceRepeat, 380L)
                } else if (hit.id == " ") {
                    spaceStartX = event.getX(actionIndex)
                    spaceCursorMoved = false
                }
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val spacePtr = event.findPointerIndex(pointerId)
                if (spacePtr >= 0 && router.currentHighlights().contains(" ")) {
                    val dx = event.getX(spacePtr) - spaceStartX
                    val step = 18f * resources.displayMetrics.density
                    if (abs(dx) >= step) {
                        val move = (dx / step).toInt()
                        listener.onMoveCursor(move)
                        spaceStartX = event.getX(spacePtr)
                        spaceCursorMoved = true
                    }
                }
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val keyId = router.pointerUp(pointerId)
                if (keyId == "⌫") {
                    backspaceHeld = false
                    handler.removeCallbacks(backspaceRepeat)
                } else if (keyId != null) {
                    dispatchKey(keyId)
                }
                invalidate()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                backspaceHeld = false
                handler.removeCallbacks(backspaceRepeat)
                router.cancelAll()
                invalidate()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun dispatchKey(id: String) {
        when (id) {
            "⇧" -> {
                shifted = !shifted
                rebuildLayout(width.toFloat(), height.toFloat())
            }
            "MODE" -> {
                symbolsMode = !symbolsMode
                rebuildLayout(width.toFloat(), height.toFloat())
            }
            "LANG" -> listener.onToggleLanguage()
            "↵" -> listener.onEnter()
            " " -> if (!spaceCursorMoved) listener.onCharacter(' ')
            else -> if (id.length == 1) {
                val ch = if (!symbolsMode && shifted && id[0].isLetter()) id[0].uppercaseChar() else id[0]
                listener.onCharacter(ch)
                if (shifted) {
                    shifted = false
                    rebuildLayout(width.toFloat(), height.toFloat())
                }
            }
        }
    }
}
