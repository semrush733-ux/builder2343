package com.bwpexperts.cctvtv

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View

/** 24-hour bar: blue = recorded, red = motion / event, white line = current position. */
class TimelineView(ctx: Context, attrs: AttributeSet?) : View(ctx, attrs) {

    var dayStart = 0L
    var segments: List<Isapi.Segment> = emptyList()
        set(v) { field = v; invalidate() }
    var position = -1L
        set(v) { field = v; invalidate() }
    var onSeek: ((Long) -> Unit)? = null

    private val day = 24 * 3600 * 1000L
    private val d = resources.displayMetrics.density
    private val bg = Paint().apply { color = 0xFF1C2430.toInt() }
    private val rec = Paint().apply { color = 0xFF2F80D0.toInt() }
    private val evt = Paint().apply { color = 0xFFEF4444.toInt() }
    private val tick = Paint().apply { color = 0x66FFFFFF; strokeWidth = 1f * d }
    private val pos = Paint().apply { color = 0xFFFFFFFF.toInt(); strokeWidth = 3f * d }
    private val txt = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xB3FFFFFF.toInt(); textSize = 10f * d }
    private val r = RectF()

    private fun xOf(t: Long): Float = ((t - dayStart).toFloat() / day).coerceIn(0f, 1f) * width

    override fun onDraw(c: Canvas) {
        val top = 14f * d
        val bottom = height.toFloat()
        r.set(0f, top, width.toFloat(), bottom)
        c.drawRoundRect(r, 4f * d, 4f * d, bg)
        if (dayStart <= 0) return
        for (s in segments) {
            val x1 = xOf(s.start)
            val x2 = maxOf(xOf(s.end), x1 + 2f * d)
            c.drawRect(x1, top, x2, bottom, if (s.type == "Recording") rec else evt)
        }
        for (h in 0..24 step 3) {
            val x = width * h / 24f
            c.drawLine(x, top, x, top + 6f * d, tick)
            if (h < 24) c.drawText("%02d".format(h), x + 2f * d, 10f * d, txt)
        }
        if (position >= dayStart) {
            val x = xOf(position)
            c.drawLine(x, top - 4f * d, x, bottom, pos)
        }
    }

    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (dayStart <= 0 || width == 0) return false
        val t = dayStart + ((e.x / width).coerceIn(0f, 1f) * day).toLong()
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> { position = t; return true }
            MotionEvent.ACTION_UP -> { onSeek?.invoke(t); return true }
        }
        return super.onTouchEvent(e)
    }
}
