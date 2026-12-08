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
    private var speed = 1f
    private lateinit var timeline: TimelineView
    private lateinit var speedBtn: TextView
    private var timelineCam = -1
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
        timeline = findViewById(R.id.timeline)
        speedBtn = findViewById(R.id.bSpeed)
        timeline.onSeek = { t -> seekTarget = null; playAt(t) }
        profile = Store.active(this)
        cam = intent.getIntExtra("cam", -1)
        pendingMs = intent.getLongExtra("time", -1L)

        findViewById<View>(R.id.bMinus10).setOnClickListener { seekBy(-10 * 60000L) }
        findViewById<View>(R.id.bMinus30).setOnClickListener { seekBy(-30000L) }
        findViewById<View>(R.id.bPlay).setOnClickListener { togglePause() }
        findViewById<View>(R.id.bPlus30).setOnClickListener { seekBy(30000L) }
        findViewById<View>(R.id.bPlus10).setOnClickListener { seekBy(10 * 60000L) }
        findViewById<View>(R.id.bPick).setOnClickListener { pickCamera() }
        findViewById<View>(R.id.bPrevEvt).setOnClickListener { jumpEvent(-1) }
        findViewById<View>(R.id.bNextEvt).setOnClickListener { jumpEvent(1) }
        speedBtn.setOnClickListener { cycleSpeed() }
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
            .setTitle("Recordings of which camera?")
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
                0 -> "Today  (${df.format(c.time)})"
                1 -> "Yesterday  (${df.format(c.time)})"
                else -> df.format(c.time)
            }
        }.toMutableList()
        labels.add("▤  Older recordings · choose a month")
        labels.add("▦  Any date (calendar)")
        AlertDialog.Builder(this, dlg)
            .setTitle("Choose a day · ${profile.names.getOrNull(cam) ?: ""}")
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
            .setTitle("Choose a month")
            .setItems(months.map { mf.format(it.time) }.toTypedArray()) { _, w -> loadMonthDays(months[w]) }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun loadMonthDays(month: Calendar) {
        status.text = "Finding days with recordings on the NVR…"
        status.visibility = View.VISIBLE
        val y = month.get(Calendar.YEAR)
        val m = month.get(Calendar.MONTH) + 1
        Thread {
            val days = try { api().recordDays(profile.ch(cam), y, m) } catch (_: Exception) { null }
            runOnUiThread {
                if (player == null) status.visibility = View.GONE
                if (days == null) {
                    status.text = "Could not get the day list from the NVR, pick a date from the calendar"
                    status.visibility = View.VISIBLE
                    pickCalendar(month)
                    return@runOnUiThread
                }
                if (days.isEmpty()) {
                    AlertDialog.Builder(this, dlg)
                        .setTitle("No recordings this month")
                        .setMessage("${SimpleDateFormat("MMMM yyyy", Locale.US).format(month.time)} has no recordings of this camera on the hard disk.")
                        .setPositiveButton("Another month") { _, _ -> pickMonth() }
                        .setNegativeButton("Cancel") { _, _ -> finishIfNothing() }
                        .show()
                    return@runOnUiThread
                }
                val df = SimpleDateFormat("EEE dd MMM yyyy", Locale.US)
                val cals = days.map { d -> (month.clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, d) } }
                AlertDialog.Builder(this, dlg)
                    .setTitle("Days with recordings (${days.size})")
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
        status.text = "Searching recordings for this day…"
        status.visibility = View.VISIBLE
        Thread {
            val segs = try { api().searchSegments(profile.ch(cam), from, to) } catch (_: Exception) { null }
            runOnUiThread {
                if (player == null) status.visibility = View.GONE
                if (segs.isNullOrEmpty()) {
                    if (segs != null) {
                        status.text = "No recordings found for this day. You can still pick a time."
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
                labels.add("⏱  Pick a time (hour / minute)")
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
            .setTitle("Choose the hour")
            .setItems(labels) { _, h -> pickMinute(day, h) }
            .setOnCancelListener { finishIfNothing() }
            .show()
    }

    private fun pickMinute(day: Calendar, h: Int) {
        val mins = (0..55 step 5).toList()
        val labels = mins.map { "%02d:%02d".format(h, it) }.toTypedArray()
        AlertDialog.Builder(this, dlg)
            .setTitle("Choose the time")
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
        status.text = "Loading recording…"
        status.visibility = View.VISIBLE
        val mp = MediaPlayer(vlc)
        mp.attachViews(video, null, false, true)
        mp.videoScale = MediaPlayer.ScaleType.SURFACE_BEST_FIT
        mp.setEventListener { e ->
            when (e.type) {
                MediaPlayer.Event.Playing -> {
                    status.visibility = View.GONE
                    if (speed != 1f) mp.rate = speed
                }
                MediaPlayer.Event.EncounteredError, MediaPlayer.Event.EndReached -> {
                    status.text = "No recording at this time.\nUse ◀ ▶ or ▲ ▼ to change the time, MENU to pick a new time"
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
        loadTimeline(baseMs)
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
            else fmt.format(Date(currentMs())) + (if (paused) "   ⏸" else "") + (if (speed != 1f) "   ${speed.toInt()}x" else "")
            timeline.position = target ?: currentMs()
            handler.postDelayed(this, 500)
        }
    }

    private fun dayStartOf(ms: Long): Long = (Calendar.getInstance().apply {
        timeInMillis = ms
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }).timeInMillis

    /** Loads the recorded pieces of the shown day into the timeline (once per day / camera). */
    private fun loadTimeline(ms: Long) {
        val ds = dayStartOf(ms)
        if (ds == timeline.dayStart && cam == timelineCam) return
        timeline.dayStart = ds
        timelineCam = cam
        timeline.segments = emptyList()
        val c = cam
        Thread {
            val segs = try {
                api().searchSegments(profile.ch(c), ds, minOf(ds + 24 * 3600 * 1000L - 1000, System.currentTimeMillis()))
            } catch (_: Exception) { emptyList() }
            runOnUiThread { if (timeline.dayStart == ds && timelineCam == c) timeline.segments = segs }
        }.start()
    }

    /** Next / previous motion or event piece on the timeline. */
    private fun jumpEvent(dir: Int) {
        val now = currentMs()
        val events = timeline.segments.filter { it.type != "Recording" }.ifEmpty { timeline.segments }
        val target = if (dir > 0) events.firstOrNull { it.start > now + 5000 }?.start
        else events.lastOrNull { it.start < now - 15000 }?.start
        if (target == null) {
            status.text = if (dir > 0) "No later event on this day" else "No earlier event on this day"
            status.visibility = View.VISIBLE
            handler.postDelayed({ if (player != null) status.visibility = View.GONE }, 2500)
            return
        }
        seekTarget = null
        playAt(target)
    }

    private fun cycleSpeed() {
        speed = when (speed) { 1f -> 2f; 2f -> 4f; 4f -> 8f; else -> 1f }
        player?.rate = speed
        speedBtn.text = "Speed ${speed.toInt()}x"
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
            else -> 0L
        }
        if (delta != 0L) {
            if (event.action == KeyEvent.ACTION_DOWN) seekBy(delta)
            return true
        }
        when (event.keyCode) {
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                if (event.action == KeyEvent.ACTION_UP) cycleSpeed()
                return true
            }
            KeyEvent.KEYCODE_MEDIA_REWIND -> {
                if (event.action == KeyEvent.ACTION_UP) { speed = 8f; cycleSpeed() }
                return true
            }
            KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_MEDIA_NEXT -> {
                if (event.action == KeyEvent.ACTION_UP) jumpEvent(1)
                return true
            }
            KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                if (event.action == KeyEvent.ACTION_UP) jumpEvent(-1)
                return true
            }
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
