package com.bwpexperts.cctvtv

import android.app.Activity
import android.app.AlertDialog
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.util.VLCVideoLayout
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/** Plays NVR recordings: pick camera, day and time, then seek with the remote. */
class PlaybackActivity : Activity() {

    private var libVlc: LibVLC? = null
    private var player: MediaPlayer? = null
    private lateinit var profile: NvrProfile
    private lateinit var video: VLCVideoLayout
    private lateinit var title: TextView
    private lateinit var timeLabel: TextView
    private lateinit var status: TextView

    private var cam = -1
    private var baseMs = 0L
    private var pendingMs = -1L
    private var seekTarget: Long? = null
    private var paused = false
    private val handler = Handler(Looper.getMainLooper())
    private val dlg = android.R.style.Theme_DeviceDefault_Dialog_Alert
    private val fmt = SimpleDateFormat("EEE dd MMM yyyy   HH:mm:ss", Locale.US)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(R.layout.activity_playback)
        video = findViewById(R.id.video)
        title = findViewById(R.id.title)
        timeLabel = findViewById(R.id.timeLabel)
        status = findViewById(R.id.status)
        profile = Store.active(this)
        cam = intent.getIntExtra("cam", -1)
        pendingMs = intent.getLongExtra("time", -1L)

        findViewById<View>(R.id.bMinus10).setOnClickListener { seekBy(-10 * 60000L) }
        findViewById<View>(R.id.bMinus30).setOnClickListener { seekBy(-30000L) }
        findViewById<View>(R.id.bPlay).setOnClickListener { togglePause() }
        findViewById<View>(R.id.bPlus30).setOnClickListener { seekBy(30000L) }
        findViewById<View>(R.id.bPlus10).setOnClickListener { seekBy(10 * 60000L) }
        findViewById<View>(R.id.bPick).setOnClickListener { pickCamera() }
    }

    override fun onStart() {
        super.onStart()
        libVlc = LibVLC(this, arrayListOf("--rtsp-tcp"))
        if (cam in profile.names.indices && pendingMs > 0) {
            playAt(pendingMs)
        } else if (cam in profile.names.indices) {
            pickDay()
        } else {
            pickCamera()
        }
    }

    override fun onStop() {
        super.onStop()
        handler.removeCallbacksAndMessages(null)
        if (player != null) pendingMs = currentMs()
        stopPlayer()
        libVlc?.release()
        libVlc = null
    }

    // ---------------------------------------------------------------- pickers

    private fun finishIfNothing() {
        if (player == null) finish()
    }

    private fun pickCamera() {
        val labels = profile.names.mapIndexed { i, n -> "D${i + 1} · $n" }.toTypedArray()
        AlertDialog.Builder(this, dlg)
            .setTitle("Kis camera ki recording?")
            .setItems(labels) { _, w -> cam = w; pickDay() }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun pickDay() {
        val df = SimpleDateFormat("EEE dd MMM", Locale.US)
        val days = (0..6).map { d ->
            (Calendar.getInstance().clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, -d) }
        }
        val labels = days.mapIndexed { i, c ->
            when (i) {
                0 -> "Aaj  (${df.format(c.time)})"
                1 -> "Kal  (${df.format(c.time)})"
                else -> df.format(c.time)
            }
        }.toMutableList()
        labels.add("▤  Purani recording · mahina chunein")
        labels.add("▦  Koi bhi tareekh (calendar)")
        AlertDialog.Builder(this, dlg)
            .setTitle("Din chunein · ${profile.names.getOrNull(cam) ?: ""}")
            .setItems(labels.toTypedArray()) { _, w ->
                when {
                    w < days.size -> pickSegment(days[w])
                    w == days.size -> pickMonth()
                    else -> pickCalendar()
                }
            }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun api() = Isapi(profile)

    private fun pickMonth() {
        val mf = SimpleDateFormat("MMMM yyyy", Locale.US)
        val months = (0..23).map { m ->
            (Calendar.getInstance().clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, 1); add(Calendar.MONTH, -m) }
        }
        AlertDialog.Builder(this, dlg)
            .setTitle("Mahina chunein")
            .setItems(months.map { mf.format(it.time) }.toTypedArray()) { _, w -> loadMonthDays(months[w]) }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun loadMonthDays(month: Calendar) {
        status.text = "NVR mein recording wale din dhoond raha hoon…"
        status.visibility = View.VISIBLE
        val y = month.get(Calendar.YEAR)
        val m = month.get(Calendar.MONTH) + 1
        Thread {
            val days = try { api().recordDays(profile.ch(cam), y, m) } catch (_: Exception) { null }
            runOnUiThread {
                if (player == null) status.visibility = View.GONE
                if (days == null) {
                    status.text = "NVR se din ki list nahi mili, calendar se tareekh chunein"
                    status.visibility = View.VISIBLE
                    pickCalendar(month)
                    return@runOnUiThread
                }
                if (days.isEmpty()) {
                    AlertDialog.Builder(this, dlg)
                        .setTitle("Is mahine koi recording nahi")
                        .setMessage("${SimpleDateFormat("MMMM yyyy", Locale.US).format(month.time)} mein is camera ki recording hard disk par nahi hai.")
                        .setPositiveButton("Doosra mahina") { _, _ -> pickMonth() }
                        .setNegativeButton("Cancel") { _, _ -> finishIfNothing() }
                        .show()
                    return@runOnUiThread
                }
                val df = SimpleDateFormat("EEE dd MMM yyyy", Locale.US)
                val cals = days.map { d -> (month.clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, d) } }
                AlertDialog.Builder(this, dlg)
                    .setTitle("Recording wale din (${days.size})")
                    .setItems(cals.map { "●  " + df.format(it.time) }.toTypedArray()) { _, w -> pickSegment(cals[w]) }
                    .setOnCancelListener { finishIfNothing() }
                    .show()
            }
        }.start()
    }

    private fun pickCalendar(start: Calendar = Calendar.getInstance()) {
        val d = android.app.DatePickerDialog(this, { _, y, mo, day ->
            val c = Calendar.getInstance()
            c.set(y, mo, day, 0, 0, 0)
            pickSegment(c)
        }, start.get(Calendar.YEAR), start.get(Calendar.MONTH), start.get(Calendar.DAY_OF_MONTH))
        d.datePicker.maxDate = System.currentTimeMillis()
        d.setOnCancelListener { finishIfNothing() }
        d.show()
    }

    /** Shows the recorded pieces of the day (from the NVR); falls back to hour/minute. */
    private fun pickSegment(day: Calendar) {
        val from = (day.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val to = minOf(from + 24 * 3600 * 1000L - 1000, System.currentTimeMillis())
        status.text = "Is din ki recording dhoond raha hoon…"
        status.visibility = View.VISIBLE
        Thread {
            val segs = try { api().searchSegments(profile.ch(cam), from, to) } catch (_: Exception) { null }
            runOnUiThread {
                if (player == null) status.visibility = View.GONE
                if (segs.isNullOrEmpty()) {
                    if (segs != null) {
                        status.text = "Is din NVR mein recording nahi mili. Phir bhi waqt chun kar dekh sakte hain."
                        status.visibility = View.VISIBLE
                    }
                    pickHour(day)
                    return@runOnUiThread
                }
                val tf = SimpleDateFormat("HH:mm:ss", Locale.US)
                // merge pieces that follow each other, so the list stays short
                val merged = ArrayList<Isapi.Segment>()
                for (sg in segs) {
                    val last = merged.lastOrNull()
                    if (last != null && sg.start - last.end < 60000 && sg.type == last.type) {
                        merged[merged.size - 1] = Isapi.Segment(last.start, maxOf(last.end, sg.end), last.type)
                    } else merged.add(sg)
                }
                val labels = merged.map { sg ->
                    val mins = ((sg.end - sg.start) / 60000).coerceAtLeast(1)
                    "▶  ${tf.format(Date(sg.start))} – ${tf.format(Date(sg.end))}   ·  ${sg.type}  ·  $mins min"
                }.toMutableList()
                labels.add("⏱  Waqt khud chunein (ghanta / minute)")
                AlertDialog.Builder(this, dlg)
                    .setTitle(SimpleDateFormat("EEE dd MMM yyyy", Locale.US).format(day.time) + " · recordings")
                    .setItems(labels.toTypedArray()) { _, w ->
                        if (w < merged.size) playAt(merged[w].start) else pickHour(day)
                    }
                    .setOnCancelListener { finishIfNothing() }
                    .show()
            }
        }.start()
    }

    private fun pickHour(day: Calendar) {
        val labels = (0..23).map { "%02d:00 – %02d:59".format(it, it) }.toTypedArray()
        AlertDialog.Builder(this, dlg)
            .setTitle("Ghanta chunein")
            .setItems(labels) { _, h -> pickMinute(day, h) }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun pickMinute(day: Calendar, h: Int) {
        val mins = (0..55 step 5).toList()
        val labels = mins.map { "%02d:%02d".format(h, it) }.toTypedArray()
        AlertDialog.Builder(this, dlg)
            .setTitle("Waqt chunein")
            .setItems(labels) { _, w ->
                val c = day.clone() as Calendar
                c.set(Calendar.HOUR_OF_DAY, h)
                c.set(Calendar.MINUTE, mins[w])
                c.set(Calendar.SECOND, 0)
                c.set(Calendar.MILLISECOND, 0)
                playAt(c.timeInMillis)
            }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    // ---------------------------------------------------------------- player

    private fun playAt(ms: Long) {
        val vlc = libVlc ?: return
        if (cam !in profile.names.indices) return
        stopPlayer()
        val now = System.currentTimeMillis()
        baseMs = if (ms > now - 30000) now - 60000 else ms
        paused = false
        title.text = "Recording  ·  D${cam + 1} ${profile.names[cam]}"
        status.text = "Recording load ho rahi hai…"
        status.visibility = View.VISIBLE
        val mp = MediaPlayer(vlc)
        mp.attachViews(video, null, false, true)
        mp.videoScale = MediaPlayer.ScaleType.SURFACE_BEST_FIT
        mp.setEventListener { e ->
            when (e.type) {
                MediaPlayer.Event.Playing -> status.visibility = View.GONE
                MediaPlayer.Event.EncounteredError, MediaPlayer.Event.EndReached -> {
                    status.text = "Is waqt ki recording nahi mili.\n◀ ▶ ya ▲ ▼ se waqt badlein, MENU se naya waqt chunein"
                    status.visibility = View.VISIBLE
                }
            }
        }
        val m = Media(vlc, Uri.parse(profile.playbackUrl(cam, baseMs)))
        m.setHWDecoderEnabled(true, false)
        m.addOption(":network-caching=1000")
        m.addOption(":rtsp-tcp")
        mp.media = m
        m.release()
        mp.play()
        player = mp
        handler.removeCallbacks(tick)
        handler.post(tick)
    }

    private fun stopPlayer() {
        player?.let {
            it.setEventListener(null)
            it.stop()
            it.detachViews()
            it.release()
        }
        player = null
    }

    private fun currentMs(): Long {
        val t = player?.time ?: 0L
        return baseMs + if (t > 0) t else 0L
    }

    private val tick: Runnable = object : Runnable {
        override fun run() {
            val target = seekTarget
            timeLabel.text = if (target != null) "→ " + fmt.format(Date(target))
            else fmt.format(Date(currentMs())) + if (paused) "   ⏸" else ""
            handler.postDelayed(this, 500)
        }
    }

    private val doSeek = Runnable {
        val t = seekTarget
        seekTarget = null
        if (t != null) playAt(t)
    }

    private fun seekBy(delta: Long) {
        if (player == null && cam !in profile.names.indices) return
        seekTarget = (seekTarget ?: currentMs()) + delta
        handler.removeCallbacks(doSeek)
        handler.postDelayed(doSeek, 700)
        tick.run()
        handler.removeCallbacks(tick)
        handler.postDelayed(tick, 500)
    }

    private fun togglePause() {
        val p = player ?: return
        if (paused) p.play() else p.pause()
        paused = !paused
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val delta = when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> -30000L
            KeyEvent.KEYCODE_DPAD_RIGHT -> 30000L
            KeyEvent.KEYCODE_DPAD_UP -> 10 * 60000L
            KeyEvent.KEYCODE_DPAD_DOWN -> -10 * 60000L
            KeyEvent.KEYCODE_MEDIA_REWIND -> -5 * 60000L
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> 5 * 60000L
            else -> 0L
        }
        if (delta != 0L) {
            if (event.action == KeyEvent.ACTION_DOWN) seekBy(delta)
            return true
        }
        when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_SPACE -> {
                if (event.action == KeyEvent.ACTION_UP) togglePause()
                return true
            }
            KeyEvent.KEYCODE_MENU -> {
                if (event.action == KeyEvent.ACTION_UP) pickCamera()
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }
}
