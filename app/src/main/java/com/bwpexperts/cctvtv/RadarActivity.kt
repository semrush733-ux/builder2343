package com.bwpexperts.cctvtv

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.TextView

/**
 * Draw a radar zone on a camera picture.
 * Remote: arrows move the pointer, OK = put a point, OK on the first point (or MENU / PLAY) = finish,
 * BACK = remove the last point. Touch / mouse: tap to put points.
 */
class RadarActivity : Activity() {

    private lateinit var profile: NvrProfile
    private lateinit var cfg: RadarConfig
    private var cam = 0
    private var editIndex = -1          // index in the zone list when editing an existing zone
    private lateinit var board: Board
    private lateinit var hint: TextView
    private val handler = Handler(Looper.getMainLooper())
    private val dlgTheme = android.R.style.Theme_DeviceDefault_Dialog_Alert

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        profile = Store.active(this)
        cfg = RadarConfig(this)
        cam = intent.getIntExtra("cam", 0)
        editIndex = intent.getIntExtra("edit", -1)

        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        board = Board(this)
        root.addView(board, FrameLayout.LayoutParams(-1, -1))
        hint = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 15f
            setBackgroundColor(0xCC0B1220.toInt())
            setPadding(24, 12, 24, 12)
            text = "Loading the picture of ${camName()} …"
        }
        root.addView(hint, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = 16 })
        setContentView(root)

        val zones = cfg.zones(profile.id)
        if (editIndex in zones.indices) board.points.addAll(zones[editIndex].pts)
        loadPicture()
    }

    private fun camName() = "D${cam + 1} " + (profile.names.getOrNull(cam) ?: "")

    private fun loadPicture() {
        val ch = profile.ch(cam)
        Thread {
            val jpeg = try { Isapi(profile).snapshot(ch) } catch (_: Exception) { null }
            val bmp = jpeg?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            handler.post {
                if (isFinishing) return@post
                if (bmp == null) {
                    hint.text = "Could not load a picture from ${camName()}. Check the camera, then try again."
                    return@post
                }
                board.picture = bmp
                board.invalidate()
                showHint()
            }
        }.start()
    }

    private fun showHint() {
        val n = board.points.size
        hint.text = "${camName()}  ·  Radar zone  ·  " + when {
            n == 0 -> "arrows = move pointer   OK = put first point"
            n < 3 -> "$n point${if (n > 1) "s" else ""}  ·  OK = next point   BACK = undo"
            else -> "$n points  ·  OK on the first point (or MENU) = finish   BACK = undo"
        }
    }

    // ---------------------------------------------------------------- remote

    private var stepMul = 1f

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (board.picture == null) return super.onKeyDown(keyCode, event)
        // longer hold = faster pointer
        stepMul = if (event.repeatCount > 8) 4f else if (event.repeatCount > 2) 2f else 1f
        val s = 0.012f * stepMul
        when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> board.move(-s, 0f)
            KeyEvent.KEYCODE_DPAD_RIGHT -> board.move(s, 0f)
            KeyEvent.KEYCODE_DPAD_UP -> board.move(0f, -s)
            KeyEvent.KEYCODE_DPAD_DOWN -> board.move(0f, s)
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                if (event.repeatCount == 0) addPoint(board.cx, board.cy)
            }
            KeyEvent.KEYCODE_MENU, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PLAY -> finishShape()
            else -> return super.onKeyDown(keyCode, event)
        }
        return true
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (board.points.isNotEmpty()) {
            board.points.removeAt(board.points.size - 1)
            board.invalidate()
            showHint()
            return
        }
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Leave without saving?")
            .setPositiveButton("Leave") { _, _ -> finish() }
            .setNegativeButton("Stay", null)
            .show()
    }

    private fun addPoint(x: Float, y: Float) {
        val p = board.points
        if (p.size >= 3 && board.nearFirst(x, y)) { finishShape(); return }
        if (p.size >= 16) { toastHint("16 points is the most. OK on the first point to finish."); return }
        p.add(x.coerceIn(0f, 1f) to y.coerceIn(0f, 1f))
        board.invalidate()
        showHint()
    }

    private fun toastHint(s: String) {
        hint.text = s
        handler.postDelayed({ showHint() }, 2500)
    }

    private fun finishShape() {
        if (board.points.size < 3) { toastHint("Put at least 3 points first."); return }
        val zones = cfg.zones(profile.id)
        val old = zones.getOrNull(editIndex)
        val et = EditText(this).apply {
            setSingleLine()
            setText(old?.name ?: "Zone ${zones.count { it.cam == cam } + 1}")
            selectAll()
        }
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Save radar zone · ${camName()}")
            .setMessage("Name for this zone (shown in the Telegram / WhatsApp alert):")
            .setView(et)
            .setPositiveButton("Save") { _, _ ->
                val name = et.text.toString().trim().ifBlank { "Zone" }
                val z = RadarZone(cam, name, ArrayList(board.points))
                if (old != null) zones[editIndex] = z else zones.add(z)
                cfg.saveZones(profile.id, zones)
                setResult(RESULT_OK)
                android.widget.Toast.makeText(this,
                    "Radar zone \"$name\" saved. Radar: ${cfg.modeLabel}", android.widget.Toast.LENGTH_LONG).show()
                finish()
            }
            .setNeutralButton("Draw again") { _, _ -> board.points.clear(); board.invalidate(); showHint() }
            .setNegativeButton("Keep drawing", null)
            .show()
    }

    // ---------------------------------------------------------------- drawing surface

    inner class Board(c: Context) : View(c) {
        var picture: Bitmap? = null
        val points = ArrayList<Pair<Float, Float>>()
        var cx = 0.5f
        var cy = 0.5f
        private val img = RectF()
        private val fill = Paint().apply { color = Color.argb(70, 239, 68, 68) }
        private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(239, 68, 68); strokeWidth = 5f; style = Paint.Style.STROKE }
        private val dash = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(200, 239, 68, 68); strokeWidth = 3f; style = Paint.Style.STROKE
            pathEffect = android.graphics.DashPathEffect(floatArrayOf(14f, 10f), 0f)
        }
        private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        private val dotRing = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(239, 68, 68); style = Paint.Style.STROKE; strokeWidth = 4f }
        private val first = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(34, 197, 94); style = Paint.Style.STROKE; strokeWidth = 5f }
        private val cur = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }
        private val curEdge = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeWidth = 3f }

        init { isFocusable = true }

        fun move(dx: Float, dy: Float) {
            cx = (cx + dx).coerceIn(0f, 1f)
            cy = (cy + dy).coerceIn(0f, 1f)
            invalidate()
        }

        fun nearFirst(x: Float, y: Float): Boolean {
            val f = points.firstOrNull() ?: return false
            val dx = (x - f.first) * img.width(); val dy = (y - f.second) * img.height()
            return dx * dx + dy * dy < 28f * 28f
        }

        private fun sx(x: Float) = img.left + x * img.width()
        private fun sy(y: Float) = img.top + y * img.height()

        override fun onDraw(c: Canvas) {
            val b = picture ?: return
            // fit the picture to the screen, keep its shape
            val s = minOf(width / b.width.toFloat(), height / b.height.toFloat())
            val w = b.width * s; val h = b.height * s
            img.set((width - w) / 2, (height - h) / 2, (width + w) / 2, (height + h) / 2)
            c.drawBitmap(b, null, img, null)

            // other zones already saved on this camera (faint)
            val others = cfg.zones(profile.id).withIndex().filter { it.value.cam == cam && it.index != editIndex }.map { it.value }
            for (z in others) {
                val p = Path()
                z.pts.forEachIndexed { i, (x, y) -> if (i == 0) p.moveTo(sx(x), sy(y)) else p.lineTo(sx(x), sy(y)) }
                p.close()
                c.drawPath(p, Paint().apply { color = Color.argb(40, 59, 156, 255) })
                c.drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(160, 59, 156, 255); strokeWidth = 3f; style = Paint.Style.STROKE })
            }

            if (points.isNotEmpty()) {
                val p = Path()
                points.forEachIndexed { i, (x, y) -> if (i == 0) p.moveTo(sx(x), sy(y)) else p.lineTo(sx(x), sy(y)) }
                if (points.size >= 3) {
                    val closed = Path(p).apply { close() }
                    c.drawPath(closed, fill)
                }
                c.drawPath(p, line)
                // rubber band line from the last point to the pointer
                val last = points.last()
                c.drawLine(sx(last.first), sy(last.second), sx(cx), sy(cy), dash)
                points.forEachIndexed { i, (x, y) ->
                    c.drawCircle(sx(x), sy(y), 9f, dot)
                    c.drawCircle(sx(x), sy(y), 9f, dotRing)
                    if (i == 0 && points.size >= 3) c.drawCircle(sx(x), sy(y), 20f, first)
                }
            }
            // pointer (mouse arrow)
            val px = sx(cx); val py = sy(cy)
            val arrow = Path().apply {
                moveTo(px, py); lineTo(px, py + 34f); lineTo(px + 9f, py + 26f)
                lineTo(px + 16f, py + 40f); lineTo(px + 22f, py + 37f); lineTo(px + 15f, py + 23f)
                lineTo(px + 26f, py + 23f); close()
            }
            c.drawPath(arrow, cur)
            c.drawPath(arrow, curEdge)
        }

        override fun onTouchEvent(e: MotionEvent): Boolean {
            if (picture == null || img.width() <= 0f) return true
            val x = (e.x - img.left) / img.width()
            val y = (e.y - img.top) / img.height()
            if (x !in 0f..1f || y !in 0f..1f) return true
            cx = x; cy = y
            if (e.action == MotionEvent.ACTION_UP) addPoint(x, y) else invalidate()
            return true
        }

        override fun onGenericMotionEvent(e: MotionEvent): Boolean {
            // mouse pointer moving over the picture (air mouse / USB mouse)
            if (e.action == MotionEvent.ACTION_HOVER_MOVE && img.width() > 0f) {
                cx = ((e.x - img.left) / img.width()).coerceIn(0f, 1f)
                cy = ((e.y - img.top) / img.height()).coerceIn(0f, 1f)
                invalidate()
                return true
            }
            return super.onGenericMotionEvent(e)
        }
    }
}
