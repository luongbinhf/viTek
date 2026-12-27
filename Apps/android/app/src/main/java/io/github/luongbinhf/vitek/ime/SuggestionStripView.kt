package io.github.luongbinhf.vitek.ime

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView
import io.github.luongbinhf.vitek.core.VitekCoreBridge

/**
 * Compact horizontal suggestion strip showing ranked candidates, inline calculation (=teal),
 * emoji (:shortcode), and homophone fix cues (amber).
 */
class SuggestionStripView(
    context: Context,
    private val onPick: (Int, VitekCoreBridge.Candidate) -> Unit
) : HorizontalScrollView(context) {

    private val row = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        val pad = (6 * resources.displayMetrics.density).toInt()
        setPadding(pad, pad / 2, pad, pad / 2)
    }

    init {
        isHorizontalScrollBarEnabled = false
        setBackgroundColor(Color.parseColor("#DDE3EC"))
        addView(row)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val h = (42 * resources.displayMetrics.density).toInt()
        super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY))
    }

    fun render(candidates: List<VitekCoreBridge.Candidate>) {
        row.removeAllViews()
        val d = resources.displayMetrics.density
        candidates.forEachIndexed { idx, cand ->
            val pill = TextView(context).apply {
                text = when (cand.source) {
                    6 -> "= ${cand.text}"
                    7 -> "✦ ${cand.text}"
                    else -> cand.text
                }
                textSize = 14f
                setTextColor(
                    when (cand.source) {
                        6 -> Color.parseColor("#0F766E")
                        7 -> Color.parseColor("#B45309")
                        else -> Color.parseColor("#0F172A")
                    }
                )
                background = GradientDrawable().apply {
                    setColor(if (idx == 0) Color.WHITE else Color.parseColor("#EEF2F7"))
                    cornerRadius = 10f * d
                }
                setPadding((12 * d).toInt(), (5 * d).toInt(), (12 * d).toInt(), (5 * d).toInt())
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                lp.marginEnd = (6 * d).toInt()
                layoutParams = lp
                setOnClickListener { onPick(idx, cand) }
            }
            row.addView(pill)
        }
    }
}
