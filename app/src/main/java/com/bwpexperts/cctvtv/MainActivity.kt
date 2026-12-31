package com.bwpexperts.cctvtv

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.DragEvent
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.view.Gravity
import android.graphics.Color
import android.widget.ImageView
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.FileProvider
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.util.VLCVideoLayout
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : Activity() {

    companion object {
        /** PIN entered for this session (cleared when the app goes to the background). */
        var unlocked = false
    }

    private var libVlc: LibVLC? = null
    private val gridPlayers = ArrayList<MediaPlayer>()

    private class Tile(val cam: Int, val view: View, val video: VLCVideoLayout, val sub: Boolean, val slot: Int)
    private val camTiles = ArrayList<Tile>()
    private var settingsTile: View? = null

    private lateinit var profile: NvrProfile
    private lateinit var app: AppSettings
    private lateinit var st: ViewState
    private var isapi: Isapi? = null
    private var monitor: AlertMonitor? = null
    private var statusThread: Thread? = null
    @Volatile private var statusRunning = false
    private val offline = HashSet<Int>()
    private val subFailed = HashSet<Int>()   // cameras whose sub stream didn't play
    private val lastAlertAt = HashMap<String, Long>()

    private lateinit var gridView: GridLayout
    private lateinit var fullView: FrameLayout
    private lateinit var fullVideo: VLCVideoLayout
    private lateinit var fullTitle: TextView
    private lateinit var fullHint: TextView
    private lateinit var clock: TextView
    private lateinit var nvrLabel: TextView
    private lateinit var modeLabel: TextView
    private lateinit var banner: TextView
    private lateinit var menuPanel: View
    private lateinit var menuItems: LinearLayout
    private lateinit var menuBtn: TextView

    private var fullPlayer: MediaPlayer? = null
    private var bot: TelegramBot? = null
    private var onlineView: OnlineView? = null
    private var dimView: View? = null
    private var lastInputAt = System.currentTimeMillis()
    private var pipFromGrid = false
    private var ptzMode = false
    private val ptzExec = java.util.concurrent.Executors.newSingleThreadExecutor()

    /** Frozen-stream watchdog: player -> (last time, when it last changed, how to restart it). */
    private class Watch(var lastTime: Long, var changedAt: Long, val restart: () -> Unit) {
        var video: View? = null     // box to check for a broken grey picture
        var greyCount = 0
    }
    private val watches = HashMap<MediaPlayer, Watch>()
    private var current = -1          // camera full screen, -1 = grid
    private var lastFocusCam = -1
    private var moveCam = -1          // camera picked up with the remote
    private var dragCam = -1          // camera dragged by touch / mouse
    private var alertCam = -1         // camera shown big because of a motion alert
    private var tourOn = false
    private var zoomMode = false
    private var zoom = 1f
    private var audioOn = true
    private var ownNav = false
    private var started = false
    private val handler = Handler(Looper.getMainLooper())
    private val dlgTheme = android.R.style.Theme_DeviceDefault_Dialog_Alert
    private lateinit var scaleDetector: ScaleGestureDetector
    private var lastTouchX = 0f
    private var lastTouchY = 0f

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(R.layout.activity_main)
        gridView = findViewById(R.id.grid)
        fullView = findViewById(R.id.full)
        fullVideo = findViewById(R.id.fullVideo)
        fullTitle = findViewById(R.id.fullTitle)
        fullHint = findViewById(R.id.fullHint)
        clock = findViewById(R.id.clock)
        nvrLabel = findViewById(R.id.nvr)
        modeLabel = findViewById(R.id.modeLabel)
        banner = findViewById(R.id.banner)
        dimView = findViewById(R.id.dimView)
        menuPanel = findViewById(R.id.menuPanel)
        menuItems = findViewById(R.id.menuItems)
        menuBtn = findViewById(R.id.menuBtn)
        menuBtn.setOnClickListener { openPanel() }

        fullView.setOnClickListener {
            when {
                zoomMode -> cycleZoom()
                zoom > 1f -> resetZoom()
                else -> backToGrid()
            }
        }
        fullView.setOnLongClickListener { showFullMenu(); true }
        scaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(d: ScaleGestureDetector): Boolean {
                setZoom(zoom * d.scaleFactor)
                return true
            }
        })
        fullView.setOnTouchListener { _, ev ->
            scaleDetector.onTouchEvent(ev)
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> { lastTouchX = ev.x; lastTouchY = ev.y }
                MotionEvent.ACTION_MOVE -> if (zoom > 1f && ev.pointerCount == 1 && !scaleDetector.isInProgress) {
                    pan(ev.x - lastTouchX, ev.y - lastTouchY)
                    lastTouchX = ev.x
                    lastTouchY = ev.y
                }
            }
            scaleDetector.isInProgress || ev.pointerCount > 1
        }
    }

    private var visible = false        // app on screen (video playing)
    private var settingsSig = ""

    /** Settings fingerprint (without counters that change by themselves). */
    private fun currentSig(): String = getSharedPreferences("store", MODE_PRIVATE).all
        .filterKeys { k -> k != "tgOffset" && !k.startsWith("last") && !k.startsWith("sched_") }
        .toSortedMap().toString()

    override fun onStart() {
        super.onStart()
        ownNav = false
        // settings changed (Settings screen, restore): restart the background part with them
        if (started && currentSig() != settingsSig) stopAll()
        profile = Store.active(this)
        app = Store.app(this)
        if (!profile.isSet) {
            openOwn(Intent(this, SettingsActivity::class.java))
            return
        }
        if (app.pin.isNotEmpty() && !unlocked) {
            if (!started) startAll()        // alerts + Telegram run even before the PIN is typed
            askPin { unlocked = true; showUi() }
            return
        }
        startAll()
        showUi()
    }

    /** Background part: NVR events, Telegram bot, online view. Keeps running when the app is hidden. */
    private fun startAll() {
        if (started) return
        started = true
        settingsSig = currentSig()
        st = ViewState.load(this, profile.id, profile.names.size)
        Telegram.configure(app)
        nvrLabel.text = "${profile.label.ifBlank { "NVR" }} · ${profile.ip}"
        isapi = Isapi(profile)
        libVlc = LibVLC(this, arrayListOf("--rtsp-tcp", "--network-caching=400"))
        moveCam = -1
        alertCam = -1
        offline.clear()
        startMonitors()
        KeepAliveService.start(this)
    }

    /** Screen part: live video. Only while the app is on screen. */
    private fun showUi() {
        if (!started || visible) return
        visible = true
        if (current in st.visible()) showFull(current) else {
            current = -1
            rebuild()
        }
        handler.removeCallbacks(clockTick)
        handler.post(clockTick)
    }

    private fun hideUi() {
        if (!visible) return
        visible = false
        stopTour()
        handler.removeCallbacks(clockTick)
        handler.removeCallbacks(alertEnd)
        handler.removeCallbacks(nightReturn)
        nightAuto = false
        alertCam = -1
        stopGrid()
        stopFull()
        gridView.removeAllViews()
        camTiles.clear()
        menuPanel.visibility = View.GONE
    }

    override fun onStop() {
        super.onStop()
        if (!ownNav) unlocked = false
        hideUi()
    }

    override fun onDestroy() {
        super.onDestroy()
        stopAll()
        if (isFinishing) KeepAliveService.stop(this)
    }

    /** Stops everything (background too). */
    private fun stopAll() {
        hideUi()
        if (!started) return
        started = false
        voicePlayer?.let { it.stop(); it.release() }
        voicePlayer = null
        for (mp in clipPlayers) { mp.stop(); mp.release() }
        clipPlayers.clear()
        onlineView?.stop()
        onlineView = null
        detectorObj?.close()
        detectorObj = null
        tts?.shutdown()
        tts = null
        tourOn = false
        handler.removeCallbacksAndMessages(null)
        stopMonitors()
        stopGrid()
        stopFull()
        libVlc?.release()
        libVlc = null
    }

    private fun exitCompletely() {
        stopAll()
        KeepAliveService.stop(this)
        finishAndRemoveTask()
    }

    private fun openOwn(i: Intent) {
        ownNav = true
        startActivity(i)
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()
    private fun camLabel(i: Int) = if (i in profile.names.indices) "D${i + 1} ${profile.names[i]}" else "D${i + 1}"

    // ================================================================ PIN

    private fun askPin(onOk: () -> Unit) {
        val et = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
            hint = "PIN"
        }
        val d = AlertDialog.Builder(this, dlgTheme)
            .setTitle("Home CCTV · Enter PIN")
            .setView(et)
            .setCancelable(false)
            .setPositiveButton("OK", null)
            .setNegativeButton("Close app") { _, _ -> finish() }
            .create()
        d.setOnShowListener {
            d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                if (et.text.toString() == app.pin) {
                    d.dismiss()
                    onOk()
                } else {
                    et.setText("")
                    et.error = "Wrong PIN"
                }
            }
        }
        d.show()
    }

    // ================================================================ NVR alerts + status

    private fun startMonitors() {
        val api = isapi ?: return
        checkHdd()
        bot = TelegramBot(this, handler, { cmd, arg, chat -> onBotCommand(cmd, arg, chat) }, { bytes -> onBackupReceived(bytes) },
            { bytes, ext -> playVoice(bytes, ext) })
            .also { it.start() }
        handler.removeCallbacks(minuteTick)
        handler.postDelayed(minuteTick, 10000)
        if (app.webReady) onlineView = OnlineView(api, app.webSite, app.webKey) {
            // cameras + names for the web page, read on the main thread
            st.visible().map { Triple(it, camLabel(it), profile.ch(it)) }
        }.also { it.start() }
        handler.removeCallbacks(watchdogTick)
        handler.postDelayed(watchdogTick, 20000)
        monitor = AlertMonitor(api) { ids, type -> handler.post { onAlert(ids, type) } }.also { it.start() }
        startRadar()
        statusRunning = true
        statusThread = Thread {
            while (statusRunning) {
                try {
                    val s = api.status()
                    handler.post { onStatus(s) }
                } catch (_: Exception) {
                }
                try { Thread.sleep(45000) } catch (_: InterruptedException) {}
            }
        }.apply { isDaemon = true; start() }
    }

    private fun stopMonitors() {
        stopRadar()
        bot?.stop()
        bot = null
        handler.removeCallbacks(minuteTick)
        handler.removeCallbacks(watchdogTick)
        monitor?.stop()
        monitor = null
        statusRunning = false
        statusThread?.interrupt()
        statusThread = null
    }

    private fun camForChannels(ids: List<Int>): Int {
        for (id in ids) {
            if (id <= 0) continue
            val i = profile.channels.indexOf(id)
            if (i in profile.names.indices) return i
            if (id > 32) {
                val j = profile.channels.indexOf(id - 32)
                if (j in profile.names.indices) return j
            }
        }
        return -1
    }

    private fun eventLabel(type: String): String? = when (type.lowercase()) {
        "vmd" -> "Motion"
        "linedetection" -> "Line crossing"
        "fielddetection" -> "Intrusion"
        "regionentrance" -> "Area entry"
        "regionexiting" -> "Area exit"
        "shelteralarm" -> "Camera covered"
        "facedetection" -> "Face"
        "pir", "pirmotion" -> "PIR"
        "videoloss" -> "Video loss"
        else -> null
    }

    private fun onAlert(ids: List<Int>, type: String) {
        if (!started) return
        val cam = camForChannels(ids)
        if (cam < 0) return
        val label = eventLabel(type) ?: return
        val now = System.currentTimeMillis()
        val key = "$cam/$type"
        if (now - (lastAlertAt[key] ?: 0L) < 15000) return
        lastAlertAt[key] = now
        EventLog.add(this, profile.id, cam, label)
        undim()
        if (Build.VERSION.SDK_INT >= 24 && isInPictureInPictureMode) {
            // small window over another app: switch it to the camera with the alert
            if (current != cam) showFull(cam)
        }
        val night = app.isNight(now)
        showBanner("⚠  $label  ·  ${camLabel(cam)}", if (night) 0xE6DC2626.toInt() else 0xE6F59E0B.toInt(), 6000)
        if (cam in profile.noAlert) return            // this camera is set to never alert
        if (label == "Video loss") {
            if (app.telegramAllowed(now)) sendTelegram(cam, label, null)
            return
        }
        val api = isapi
        if (app.personFilter != "off" && api != null) {
            // check the picture for a person (or vehicle) before alerting
            val ch = profile.ch(cam)
            val vehicles = app.personFilter == "person_vehicle"
            Thread {
                val jpeg = try { api.snapshot(ch) } catch (_: Exception) { null }
                val found = if (jpeg != null) detector()?.find(jpeg, vehicles) else null
                handler.post {
                    if (!started) return@post
                    if (found != null && found.isEmpty()) {
                        showBanner("Motion at ${camLabel(cam)}: no person seen, alert skipped", 0xCC334155.toInt(), 3000)
                        return@post
                    }
                    val lbl = if (!found.isNullOrEmpty())
                        found.joinToString(" + ") { it.replaceFirstChar { c -> c.uppercase() } } + " detected"
                    else label
                    if (!found.isNullOrEmpty()) EventLog.add(this, profile.id, cam, lbl)
                    actOnAlert(cam, lbl, System.currentTimeMillis(), jpeg)
                }
            }.start()
        } else {
            actOnAlert(cam, label, now, null)
        }
    }

    private var detectorObj: Detector? = null

    @Synchronized
    private fun detector(): Detector? {
        if (detectorObj == null) detectorObj = Detector(this)
        return detectorObj?.takeIf { it.available }
    }

    /** What an alert does: Telegram, night alarm / full screen, large view. */
    private fun actOnAlert(cam: Int, label: String, now: Long, jpeg: ByteArray?) {
        showBanner("⚠  $label  ·  ${camLabel(cam)}", if (app.isNight(now)) 0xE6DC2626.toInt() else 0xE6F59E0B.toInt(), 6000)
        if (app.telegramAllowed(now)) sendTelegram(cam, label, jpeg)
        if (app.alarmAllowed(now)) {
            if (app.nightAlarm) playAlarm()
            if (!visible) return
            if (app.nightFull && moveCam < 0) {
                stopTour()
                closePanel()
                showFull(cam)
                nightAuto = true
                handler.removeCallbacks(nightReturn)
                handler.postDelayed(nightReturn, 60000)
                return
            }
        }
        if (!visible || !app.motionFocus || cam !in st.visible() || moveCam >= 0 || tourOn || current >= 0) return
        handler.removeCallbacks(alertEnd)
        handler.postDelayed(alertEnd, 30000)
        if (st.split > 0) {
            alertCam = cam
            updateTileBadges()
            return
        }
        if (alertCam != cam) {
            alertCam = cam
            lastFocusCam = cam
            rebuild()
        }
    }

    // ---------- night alarm + Telegram

    private var nightAuto = false     // full screen was opened by a night alert
    private val lastTelegram = HashMap<Int, Long>()

    private val nightReturn = Runnable {
        if (nightAuto && current >= 0 && started) {
            nightAuto = false
            backToGrid()
        }
    }

    private fun playAlarm() {
        try {
            val tg = android.media.ToneGenerator(android.media.AudioManager.STREAM_ALARM, 100)
            tg.startTone(android.media.ToneGenerator.TONE_CDMA_EMERGENCY_RINGBACK, 6000)
            handler.postDelayed({ try { tg.release() } catch (_: Exception) {} }, 6500)
        } catch (_: Exception) {
            try {
                val uri = android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_ALARM)
                    ?: android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION)
                val r = android.media.RingtoneManager.getRingtone(this, uri)
                r?.play()
                handler.postDelayed({ try { r?.stop() } catch (_: Exception) {} }, 6000)
            } catch (_: Exception) {
            }
        }
    }

    /** Snapshot + caption to the user's Telegram bot (at most once a minute per camera). */
    /** Photo (+ buttons, + optional 10 s clip) to every chat, at most once a minute per camera. */
    private fun sendTelegram(cam: Int, label: String, jpegIn: ByteArray?) {
        val now = System.currentTimeMillis()
        if (now - (lastTelegram[cam] ?: 0L) < 60000) return
        lastTelegram[cam] = now
        val api = isapi
        val a = app
        val caption = "⚠ $label · ${camLabel(cam)}\n" +
            SimpleDateFormat("dd MMM yyyy  HH:mm:ss", Locale.US).format(Date(now)) + " · ${profile.label}"
        val ch = profile.ch(cam)
        val noPhoto = label == "Video loss" || label == "Offline"
        Thread {
            val jpeg = jpegIn ?: if (!noPhoto && api != null) try { api.snapshot(ch) } catch (_: Exception) { null } else null
            for (chat in Telegram.chats(a.tgChat)) {
                try {
                    Telegram.sendPhoto(a.tgToken, chat, caption, jpeg, Telegram.alertButtons(cam))
                } catch (e: Exception) {
                    handler.post { showBanner("Telegram error: ${e.message}", 0xE6DC2626.toInt(), 6000) }
                }
            }
        }.start()
        if (a.alertClip && !noPhoto) recordClip(cam, "🎬 $label · ${camLabel(cam)}")
    }

    private val clipPlayers = ArrayList<MediaPlayer>()
    private val lastClip = HashMap<Int, Long>()

    /** Records 10 seconds of the camera and sends it to Telegram (at most every 2 minutes per camera). */
    private fun recordClip(cam: Int, caption: String) {
        val vlc = libVlc ?: return
        val now = System.currentTimeMillis()
        if (now - (lastClip[cam] ?: 0L) < 120000) return
        lastClip[cam] = now
        val f = java.io.File(cacheDir, "alert_${cam}_$now.mp4")
        val mp = MediaPlayer(vlc)
        val m = Media(vlc, Uri.parse(profile.liveUrl(cam, sub = cam !in subFailed)))
        m.addOption(":network-caching=800")
        m.addOption(":rtsp-tcp")
        m.addOption(":no-audio")
        m.addOption(":sout=#std{access=file,mux=mp4,dst='${f.absolutePath}'}")
        mp.media = m
        m.release()
        mp.play()
        clipPlayers.add(mp)
        val a = app
        handler.postDelayed({
            if (clipPlayers.remove(mp)) {
                mp.stop()
                mp.release()
            }
            Thread {
                try {
                    if (f.exists() && f.length() > 20000) {
                        val bytes = f.readBytes()
                        for (chat in Telegram.chats(a.tgChat)) {
                            try { Telegram.sendVideo(a.tgToken, chat, bytes, caption) } catch (_: Exception) {}
                        }
                    }
                } finally {
                    f.delete()
                }
            }.start()
        }, 11000)
    }

    private fun sendTelegramText(text: String) {
        val a = app
        Thread {
            for (chat in Telegram.chats(a.tgChat)) try { Telegram.sendMessage(a.tgToken, chat, text) } catch (_: Exception) {}
        }.start()
    }

    // ================================================================ Telegram commands

    private var replyChat = ""        // chat that sent the current command

    private fun reply(text: String, markup: String? = null) {
        if (!app.telegramReady) return
        val a = app
        val targets = if (replyChat.isNotBlank()) listOf(replyChat) else Telegram.chats(a.tgChat)
        Thread {
            for (c in targets) try { Telegram.sendMessage(a.tgToken, c, text, markup) } catch (_: Exception) {}
        }.start()
    }

    private fun findCams(arg: String): List<Int> {
        val a = arg.trim().lowercase()
        if (a.isEmpty() || a == "all") return st.visible()
        val n = a.removePrefix("d").toIntOrNull()
        if (n != null && n - 1 in profile.names.indices) return listOf(n - 1)
        return profile.names.indices.filter { profile.names[it].lowercase().contains(a) }
    }

    private fun onBotCommand(cmd: String, arg: String, chat: String = "") {
        if (!started) return
        replyChat = chat
        if (!visible && cmd in listOf("/show", "/full", "/grid", "/live", "/tour", "/rotate")) {
            reply("📺 The app is in the background on the TV, so it can't change the screen. Open Home CCTV on the TV. (/snap still works.)")
            return
        }
        when (cmd) {
            "/start", "/help" -> reply(
                "Home CCTV commands:\n" +
                    "/snap – photo from every camera\n" +
                    "/snap 3  or  /snap gate – one camera\n" +
                    "/status – cameras, hard disk, alert mode\n" +
                    "/events – last 10 alerts\n" +
                    "/away – alerts all day (nobody home)\n" +
                    "/home – alerts off\n" +
                    "/auto – follow the night schedule\n" +
                    "/summary – today's summary now\n" +
                    "/backup – send a settings backup\n" +
                    "/say hello – the TV reads your text aloud\n" +
                    "/show 3  or  /show gate – that camera full screen on the TV\n" +
                    "/grid – back to all cameras\n" +
                    "/layout 1, 4, 6, 8, 9, 16, auto or big – screen layout\n" +
                    "/tour – auto rotate on the TV\n" +
                    "/radar on, off, auto or status – radar zones (auto = night hours only)\n" +
                    "/siren on, off or test – the farm siren\n" +
                    "📱 Phone alarm app (rings on silent): is.gd/hcctvalarm\n" +
                    "Tap 📺 Show on TV under any photo to show that camera.\n" +
                    "🎤 Send a voice note – it plays on the TV\n" +
                    "Send a HomeCCTV-backup file to restore settings.\n\n" +
                    "Or use the buttons below the message box.",
                Telegram.KEYBOARD
            )
            "/snap", "/photo" -> {
                val cams = findCams(arg)
                if (cams.isEmpty()) { reply("No camera matches \"$arg\". Try /snap 1 or /snap all"); return }
                val api = isapi ?: return
                val a = app
                val list = cams.map { it to camLabel(it) }
                val chs = cams.map { profile.ch(it) }
                val to = chat.ifBlank { Telegram.chats(a.tgChat).firstOrNull() ?: return }
                Thread {
                    list.forEachIndexed { i, (_, label) ->
                        val jpeg = try { api.snapshot(chs[i]) } catch (_: Exception) { null }
                        try {
                            Telegram.sendPhoto(a.tgToken, to,
                                "📷 $label · " + SimpleDateFormat("HH:mm:ss", Locale.US).format(Date()) +
                                    if (jpeg == null) " (no picture: camera offline?)" else "", jpeg,
                                Telegram.alertButtons(cams[i]))
                        } catch (_: Exception) {}
                    }
                }.start()
            }
            "/status" -> statusText { reply(it) }
            "/events" -> {
                val ev = EventLog.list(this, profile.id).take(10)
                val f = SimpleDateFormat("dd MMM HH:mm", Locale.US)
                reply(if (ev.isEmpty()) "No alerts yet." else "Last alerts:\n" +
                    ev.joinToString("\n") { "${f.format(Date(it.time))}  ${it.type} · ${camLabel(it.cam)}" })
            }
            "/away", "/home", "/auto" -> {
                setArmMode(cmd.removePrefix("/"))
                reply("Alert mode: ${app.armLabel}")
            }
            "/summary" -> sendSummary(force = true)
            "/backup" -> sendBackupToTelegram(chat)
            "/show", "/full" -> {
                val cams = findCams(arg)
                if (arg.isBlank() || cams.isEmpty()) { reply("Which camera? e.g. /show 3 or /show gate"); return }
                val cam = cams[0]
                stopTour()
                closePanel()
                undim()
                showFull(cam)
                reply("📺 TV now shows ${camLabel(cam)}. Send /grid to go back.")
            }
            "/grid", "/live" -> {
                stopTour()
                closePanel()
                undim()
                if (current >= 0) backToGrid() else rebuild()
                reply("📺 TV now shows all cameras.")
            }
            "/layout" -> {
                val a = arg.trim().lowercase()
                when {
                    a in listOf("1", "4", "6", "8", "9", "16") -> st.applySplit(a.toInt())
                    a == "auto" || a == "grid" -> { st.split = 0; st.focus = false }
                    a == "big" || a == "large" -> { st.split = 0; st.focus = true }
                    else -> { reply("Use /layout 1, 4, 6, 8, 9, 16, auto or big"); return }
                }
                st.save(this, profile.id)
                stopTour()
                undim()
                if (current >= 0) backToGrid() else rebuild()
                reply("📺 Layout changed: " + (if (st.split > 0) "${st.split} boxes" else if (st.focus) "one large + small" else "all cameras equal"))
            }
            "/tour", "/rotate" -> {
                undim()
                startTour()
                reply("📺 Auto rotate started (every ${app.tourSec} sec). Send /grid to stop.")
            }
            "/say", "/speak" -> {
                if (arg.isBlank()) { reply("Write the text after /say, e.g. /say Dinner is ready"); return }
                speak(arg)
                reply("🔊 Speaking on the TV: $arg")
            }
            "/radar" -> reply(radarCommand(arg), Telegram.radarKeyboard())
            "/siren" -> sirenCommand(arg) { reply(it) }
            else -> reply("Unknown command. Send /help")
        }
    }


    // ================================================================ radar zones, siren, WhatsApp

    private var radar: RadarEngine? = null
    private val radarCfg by lazy { RadarConfig(this) }
    private val sirenAutoOff = Runnable { sirenSet(false, 0) }

    private fun startRadar() {
        val api = isapi ?: return
        radar = RadarEngine(this, profile, api, handler,
            { z, jpeg, people -> onRadarHit(z, jpeg, people) },
            { from, text -> onWaCommand(from, text) }).also { it.start() }
    }

    private fun stopRadar() {
        radar?.stop()
        radar = null
    }

    private fun onRadarHit(z: RadarZone, jpeg: ByteArray, people: List<android.graphics.RectF>) {
        if (!started) return
        val cam = z.cam
        val now = System.currentTimeMillis()
        val label = "Person in radar zone \"${z.name}\""
        EventLog.add(this, profile.id, cam, label)
        undim()
        showBanner("🚨  $label  ·  ${camLabel(cam)}", 0xE6DC2626.toInt(), 8000)
        val cfg = radarCfg
        val a = app
        val caption = "🚨 $label\n${camLabel(cam)} · " +
            SimpleDateFormat("dd MMM  hh:mm:ss a", Locale.US).format(Date(now)) + "\n${profile.label}"
        Thread {
            val pic = try { Radar.annotate(jpeg, z, people) } catch (_: Exception) { jpeg }
            if (a.telegramReady) for (chat in Telegram.chats(a.tgChat)) {
                try {
                    Telegram.sendPhoto(a.tgToken, chat, caption, pic, Telegram.radarButtons(cam))
                } catch (e: Exception) {
                    handler.post { showBanner("Telegram error: ${e.message}", 0xE6DC2626.toInt(), 6000) }
                }
            }
            if (cfg.phoneOn) try {
                Radar.phoneAlarm(cfg, "Person in zone ${z.name}", caption.removePrefix("🚨 "))
            } catch (e: Exception) {
                handler.post { showBanner("Phone alarm error: ${e.message}", 0xE6DC2626.toInt(), 6000) }
            }
            if (cfg.waReady) try {
                Radar.waSend(cfg, "$caption\n\nReply: radar off · siren off · siren on", pic)
            } catch (e: Exception) {
                handler.post { showBanner("WhatsApp alert error: ${e.message}", 0xE6DC2626.toInt(), 6000) }
            }
        }.start()
        if (a.telegramReady && a.alertClip) recordClip(cam, "🎬 $label · ${camLabel(cam)}")
        if (cfg.sirenAuto && cfg.sirenReady) sirenSet(true, cfg.sirenSec)
        if (cfg.tvBeep) playAlarm()
        if (cfg.tvFull && visible && moveCam < 0) {
            stopTour()
            closePanel()
            showFull(cam)
            nightAuto = true
            handler.removeCallbacks(nightReturn)
            handler.postDelayed(nightReturn, 60000)
        }
    }

    /** Siren on for [sec] seconds (then off by itself), or off. [report] gets the result text. */
    private fun sirenSet(on: Boolean, sec: Int, report: ((String) -> Unit)? = null) {
        val cfg = radarCfg
        if (!cfg.sirenReady) {
            report?.invoke("🔇 No siren is set up yet. On the TV: ☰ Menu › Radar zones & siren › Siren.")
            return
        }
        handler.removeCallbacks(sirenAutoOff)
        if (on) handler.postDelayed(sirenAutoOff, sec * 1000L)
        Thread {
            var err = Radar.siren(cfg, on, if (on) sec else 0)
            // switching OFF must not fail quietly: try again
            var tries = 0
            while (!on && err != null && tries < 3) {
                try { Thread.sleep(2000) } catch (_: InterruptedException) {}
                err = Radar.siren(cfg, false, 0)
                tries++
            }
            handler.post {
                val msg = if (err == null) (if (on) "🚨 Siren ON for $sec seconds" else "🔇 Siren OFF")
                else "⚠ Siren did not answer: $err"
                if (err != null || report == null) showBanner(msg, if (err != null) 0xE6DC2626.toInt() else 0xE63B9CFF.toInt(), 5000)
                report?.invoke(msg)
            }
        }.start()
    }

    private fun sirenCommand(arg: String, report: (String) -> Unit) {
        when (arg.trim().lowercase()) {
            "off", "stop", "" -> sirenSet(false, 0, report)
            "on" -> sirenSet(true, radarCfg.sirenSec, report)
            "test" -> sirenSet(true, 5, report)
            else -> report("Use: siren on, siren off or siren test")
        }
    }

    /** "/radar on|off|auto|status" from Telegram or WhatsApp. Returns the reply text. */
    private fun radarCommand(arg: String): String {
        val a = arg.trim().lowercase()
        if (a in listOf("on", "off", "auto")) {
            radarCfg.mode = a
            showBanner("🛰 Radar: ${radarCfg.modeLabel}", 0xE63B9CFF.toInt(), 4000)
            if (a == "off") sirenSet(false, 0) { }
        }
        return radarStatus()
    }

    private fun radarStatus(): String {
        val c = radarCfg
        val z = c.zones(profile.id)
        return "🛰 Radar: ${c.modeLabel}" + (if (c.active()) " · watching now" else " · not watching now") + "\n" +
            "Zones: " + (if (z.isEmpty()) "none yet (on the TV hold OK on a camera › Set radar zone)"
            else z.joinToString(", ") { "${it.name} (D${it.cam + 1})" }) + "\n" +
            "Siren: " + (if (c.sirenReady) sirenLabel() + " · ${c.sirenSec} s" + (if (c.sirenAuto) "" else " · manual only") else "not set up") + "\n" +
            "WhatsApp alerts: " + (if (c.waReady) Radar.numbers(c.waNumbers).size.toString() + " number(s)" else "off") +
            (if (radar?.detectorOk == false) "\n⚠ Person detection is not available on this TV" else "")
    }

    private fun sirenLabel() = when (radarCfg.sirenType) {
        "sonoff_diy" -> "Sonoff DIY ${radarCfg.sirenIp}"
        "sonoff_lan" -> "Sonoff eWeLink LAN ${radarCfg.sirenIp}"
        "shelly" -> "Shelly ${radarCfg.sirenIp}"
        "tasmota" -> "Tasmota ${radarCfg.sirenIp}"
        "url" -> "web address"
        else -> "none"
    }

    /** Commands typed to the WhatsApp bot, only from the saved family numbers. */
    private fun onWaCommand(from: String, text: String) {
        if (!started) return
        val f = from.filter { it.isDigit() }
        val ok = Radar.numbers(radarCfg.waNumbers).any { n -> n.length >= 9 && f.endsWith(n.filter { it.isDigit() }.takeLast(9)) }
        if (!ok) return
        val parts = text.trim().lowercase().removePrefix("/").split(Regex("\\s+"))
        val send: (String) -> Unit = { msg ->
            val cfg = radarCfg
            Thread { try { Radar.waSend(cfg, msg, null, listOf(from)) } catch (_: Exception) {} }.start()
        }
        when (parts.firstOrNull()) {
            "radar" -> send(radarCommand(parts.getOrElse(1) { "status" }))
            "siren" -> sirenCommand(parts.getOrElse(1) { "off" }, send)
            "status" -> send(radarStatus())
            "help" -> send("Home CCTV: radar on · radar off · radar auto · radar status · siren on · siren off · siren test")
        }
    }

    private fun openRadarDraw(cam: Int, edit: Int = -1) {
        openOwn(Intent(this, RadarActivity::class.java).putExtra("cam", cam).putExtra("edit", edit))
    }

    /** Radar zones of one camera (hold OK on a camera). */
    private fun camRadarMenu(cam: Int) {
        val all = radarCfg.zones(profile.id)
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("＋ Draw a new zone on this camera" to { openRadarDraw(cam) })
        all.withIndex().filter { it.value.cam == cam }.forEach { (i, z) ->
            items.add("✎ ${z.name}" to { zoneMenu(i) })
        }
        items.add("Radar: ${radarCfg.modeLabel}  (change)" to { radarModeMenu() })
        dialogItems("Radar zones · ${camLabel(cam)}", items)
    }

    private fun zoneMenu(i: Int) {
        val all = radarCfg.zones(profile.id)
        val z = all.getOrNull(i) ?: return
        dialogItems("${z.name} · ${camLabel(z.cam)}", listOf(
            "Draw again" to { openRadarDraw(z.cam, i) },
            "Rename" to {
                askText("Zone name", z.name) { n ->
                    val l = radarCfg.zones(profile.id)
                    l.getOrNull(i)?.name = n
                    radarCfg.saveZones(profile.id, l)
                }
            },
            "Delete this zone" to {
                val l = radarCfg.zones(profile.id)
                if (i in l.indices) l.removeAt(i)
                radarCfg.saveZones(profile.id, l)
                toast("Zone \"${z.name}\" deleted")
            },
        ))
    }

    private fun radarModeMenu() {
        val modes = listOf("auto", "on", "off")
        val labels = listOf("Auto · only ${radarCfg.start} – ${radarCfg.end}", "ON all the time (day too)", "OFF")
        dialogItems("Radar", labels.mapIndexed { i, l ->
            ((if (modes[i] == radarCfg.mode) "✓  " else "     ") + l) to { radarCommand(modes[i]); Unit }
        })
    }

    private fun validTime(s: String) = Regex("^([01]?\\d|2[0-3]):[0-5]\\d$").matches(s.trim())

    /** ☰ Menu › Radar zones & siren */
    private fun radarMenu() {
        val c = radarCfg
        val zones = c.zones(profile.id)
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("Radar: ${c.modeLabel}" + (if (c.active()) "  (watching now)" else "") to { radarModeMenu() })
        items.add("Radar hours: ${c.start} – ${c.end}" to {
            askText("Radar starts at (24-hour, e.g. 22:00)", c.start) { s ->
                if (!validTime(s)) { toast("Write the time like 22:00"); return@askText }
                askText("Radar ends at (e.g. 06:00)", c.end) { e ->
                    if (!validTime(e)) { toast("Write the time like 06:00"); return@askText }
                    c.start = s.trim(); c.end = e.trim()
                    toast("Radar hours: ${c.start} – ${c.end}")
                }
            }
        })
        items.add("Zones: " + (if (zones.isEmpty()) "none yet · tap to draw one" else zones.joinToString(", ") { "${it.name} (D${it.cam + 1})" }) to {
            val l = ArrayList<Pair<String, () -> Unit>>()
            zones.forEachIndexed { i, z -> l.add("✎ ${z.name} · ${camLabel(z.cam)}" to { zoneMenu(i) }) }
            l.add("＋ Draw a new zone · pick camera" to {
                dialogItems("Draw a zone on which camera?", st.visible().map { cam -> camLabel(cam) to { openRadarDraw(cam) } })
            })
            dialogItems("Radar zones", l)
        })
        items.add("Alert when a person: " + (if (c.dwellSec >= 2) "stays in the zone 2 seconds" else "touches the zone") to {
            dialogItems("Alert when a person …", listOf(
                "touches the zone (fastest)" to { c.dwellSec = 0 },
                "stays in the zone 2 seconds (fewer false alerts)" to { c.dwellSec = 2 },
            ))
        })
        items.add("Wait between alerts of one zone: ${c.cooldownSec / 60} min" to {
            dialogItems("Wait between alerts", listOf(1, 2, 5, 10).map { m -> "$m minute${if (m > 1) "s" else ""}" to { c.cooldownSec = m * 60 } })
        })
        items.add((if (c.tvBeep) "✓" else "✗") + "  Beep on the TV" to { c.tvBeep = !c.tvBeep })
        items.add((if (c.tvFull) "✓" else "✗") + "  Show the camera full screen on the TV" to { c.tvFull = !c.tvFull })
        items.add("Siren: " + (if (c.sirenReady) sirenLabel() else "not set up") to { sirenSetup() })
        items.add("Siren sounds for: ${c.sirenSec} s" to {
            dialogItems("Siren sounds for", listOf(30, 60, 120, 300).map { v -> "$v seconds" to { c.sirenSec = v } })
        })
        items.add((if (c.sirenAuto) "✓" else "✗") + "  Siren starts by itself on a radar alert" to { c.sirenAuto = !c.sirenAuto })
        items.add("Test siren (5 seconds)" to { sirenSet(true, 5) { toast(it) } })
        items.add("🔇 Siren OFF now" to { sirenSet(false, 0) { toast(it) } })
        items.add("📱 Phone alarm app (rings even on silent): " + (if (c.phoneOn) "ON" else "OFF") to { phoneAlarmMenu() })
        items.add("📱 Set up Telegram & WhatsApp with your phone (QR)" to { showPhoneSetup() })
        items.add("WhatsApp alerts: " + (if (c.waReady) Radar.numbers(c.waNumbers).joinToString() else "off") + "  (type with remote)" to { waSetup() })
        items.add("Send a test alert (Telegram + WhatsApp)" to {
            val a = app
            val msg = "✅ Home CCTV radar test · ${profile.label}\n" + radarStatus()
            Thread {
                var res = ""
                if (a.telegramReady) res += try { for (ch in Telegram.chats(a.tgChat)) Telegram.sendMessage(a.tgToken, ch, msg); "Telegram OK. " } catch (e: Exception) { "Telegram: ${e.message}. " }
                if (c.waReady) res += try { Radar.waSend(c, msg, null); "WhatsApp OK." } catch (e: Exception) { "WhatsApp: ${e.message}" }
                handler.post { toast(res.ifBlank { "Telegram and WhatsApp are not set up" }) }
            }.start()
        })
        dialogItems("🛰 Radar zones & siren", items)
    }

    private fun sirenSetup() {
        val c = radarCfg
        dialogItems("Siren Wi-Fi switch", listOf(
            "Sonoff DIY mode (MINI R2 / MINI R3 / Basic R3)" to {
                c.sirenType = "sonoff_diy"
                askText("Sonoff IP address (e.g. 192.168.1.50)", c.sirenIp) { ip ->
                    c.sirenIp = ip
                    askText("Sonoff device ID (10 letters, from the eWeLink app). Leave empty if not asked.", c.sirenDevId) { c.sirenDevId = it.trim() }
                }
            },
            "Sonoff eWeLink LAN (Basic R4 and newer · needs device key)" to {
                c.sirenType = "sonoff_lan"
                askText("Sonoff IP address (e.g. 192.168.1.50)", c.sirenIp) { ip ->
                    c.sirenIp = ip
                    askText("Sonoff device ID (10 letters)", c.sirenDevId) { id ->
                        c.sirenDevId = id.trim()
                        askText("Sonoff device key (from the eWeLink account)", c.sirenDevKey) { c.sirenDevKey = it.trim() }
                    }
                }
            },
            "Shelly (1 / 1PM / Plus / Gen3)" to {
                c.sirenType = "shelly"
                askText("Shelly IP address", c.sirenIp) { c.sirenIp = it }
            },
            "Tasmota (any switch flashed with Tasmota)" to {
                c.sirenType = "tasmota"
                askText("Switch IP address", c.sirenIp) { c.sirenIp = it }
            },
            "Other: my own ON and OFF web addresses" to {
                c.sirenType = "url"
                askText("Web address that turns the siren ON", c.sirenOnUrl.ifBlank { "http://" }) { on ->
                    c.sirenOnUrl = on
                    askText("Web address that turns the siren OFF", c.sirenOffUrl.ifBlank { "http://" }) { c.sirenOffUrl = it }
                }
            },
            "No siren" to { c.sirenType = "none" },
        ))
    }

    /** Pairing QR + settings for the phone alarm app. */
    private fun phoneAlarmMenu() {
        val c = radarCfg
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(16), dp(8), dp(16), dp(8))
        }
        box.addView(ImageView(this).apply { setImageBitmap(PhoneSetup.qr(c.phonePairLink)) }, LinearLayout.LayoutParams(dp(200), dp(200)))
        box.addView(TextView(this).apply {
            text = "1. Install CCTV Alarm on the phone:\n    is.gd/hcctvalarm  (or the link in Telegram /help)\n" +
                "2. Scan this code with the phone camera, or type the code in the app:\n\n        ${c.phoneCodePretty}\n\n" +
                "When the radar sees a person, every paired phone rings for 1 minute, even on silent, wherever it is (needs internet)."
            setTextColor(Color.WHITE)
            textSize = 14f
            setPadding(0, dp(10), 0, 0)
        })
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("📱 Phone alarm · " + (if (c.phoneOn) "ON" else "OFF"))
            .setView(box)
            .setPositiveButton("Test: ring phones") { _, _ ->
                Thread {
                    val r = try { Radar.phoneAlarm(c, "Test alarm", "Test from Home CCTV TV · ${profile.label}"); "Test sent to the phones" }
                    catch (e: Exception) { "Phone alarm error: ${e.message}" }
                    handler.post { toast(r) }
                }.start()
            }
            .setNeutralButton(if (c.phoneOn) "Turn OFF" else "Turn ON") { _, _ -> c.phoneOn = !c.phoneOn; toast("Phone alarm " + if (c.phoneOn) "ON" else "OFF") }
            .setNegativeButton("Close", null)
            .show()
    }

    /** QR code on the TV → setup page on the phone (same Wi-Fi). */
    private fun showPhoneSetup() {
        var dlg: AlertDialog? = null
        val ps = PhoneSetup(this) { msg ->
            handler.post {
                dlg?.dismiss()
                toast("Saved from phone. $msg")
                // restart Telegram bot / alerts with the new details
                val wasVisible = visible
                stopAll()
                profile = Store.active(this)
                app = Store.app(this)
                startAll()
                if (wasVisible) showUi()
            }
        }
        val url = ps.start()
        if (url == null) { toast("The TV has no Wi-Fi / network address right now."); return }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(16), dp(8), dp(16), dp(8))
        }
        box.addView(ImageView(this).apply { setImageBitmap(PhoneSetup.qr(url)) }, LinearLayout.LayoutParams(dp(220), dp(220)))
        box.addView(TextView(this).apply {
            text = "1. Connect your phone to the same Wi-Fi as this TV.\n2. Scan this code with the phone camera.\n" +
                "3. Fill in Telegram and WhatsApp, press Save.\n\nOr open on the phone:  $url"
            setTextColor(Color.WHITE)
            textSize = 14f
            setPadding(0, dp(10), 0, 0)
        })
        val d = AlertDialog.Builder(this, dlgTheme)
            .setTitle("📱 Set up with your phone")
            .setView(box)
            .setNegativeButton("Close", null)
            .create()
        dlg = d
        d.setOnDismissListener { ps.stop() }
        d.show()
    }

    private fun waSetup() {
        val c = radarCfg
        askText("WhatsApp bot portal: alert address (from your bot portal)", c.waUrl.ifBlank { "https://" }) { url ->
            c.waUrl = if (url.trim() == "https://") "" else url.trim()
            askText("Portal API key", c.waKey) { key ->
                c.waKey = key.trim()
                askText("WhatsApp numbers for alerts, with country code, comma between (e.g. 923001234567, 923331234567)", c.waNumbers) {
                    c.waNumbers = it
                    toast(if (c.waReady) "WhatsApp alerts ON for ${Radar.numbers(c.waNumbers).size} number(s)" else "WhatsApp alerts OFF")
                }
            }
        }
    }

    // ================================================================ voice to TV

    private var voicePlayer: MediaPlayer? = null
    private var tts: android.speech.tts.TextToSpeech? = null

    /** Plays a voice note / audio file sent to the bot through the TV speakers. */
    private fun playVoice(bytes: ByteArray, ext: String) {
        val vlc = libVlc ?: return
        undim()
        try {
            val f = java.io.File(cacheDir, "voice_${System.currentTimeMillis()}.$ext")
            f.writeBytes(bytes)
            voicePlayer?.let { it.stop(); it.release() }
            val mp = MediaPlayer(vlc)
            mp.setEventListener { ev ->
                if (ev.type == MediaPlayer.Event.EndReached || ev.type == MediaPlayer.Event.EncounteredError) {
                    handler.post {
                        if (voicePlayer === mp) { mp.release(); voicePlayer = null }
                        fullPlayer?.volume = if (audioOn) 100 else 0
                        f.delete()
                    }
                }
            }
            val media = Media(vlc, Uri.fromFile(f))
            mp.media = media
            media.release()
            fullPlayer?.volume = 0          // quiet the camera sound while the voice plays
            mp.volume = 100
            mp.play()
            voicePlayer = mp
            showBanner("🔊  Voice message from phone", 0xE63B9CFF.toInt(), 6000)
            reply("🔊 Playing on the TV")
        } catch (e: Exception) {
            reply("Could not play the voice message: ${e.message}")
        }
    }

    /** Reads text aloud with the TV's text-to-speech voice. */
    private fun speak(text: String) {
        undim()
        showBanner("🔊  $text", 0xE63B9CFF.toInt(), 8000)
        val t = tts
        if (t != null) {
            t.speak(text, android.speech.tts.TextToSpeech.QUEUE_ADD, null, "hcctv" + System.currentTimeMillis())
            return
        }
        var created: android.speech.tts.TextToSpeech? = null
        created = android.speech.tts.TextToSpeech(this) { status ->
            if (status == android.speech.tts.TextToSpeech.SUCCESS) {
                tts = created
                created?.speak(text, android.speech.tts.TextToSpeech.QUEUE_ADD, null, "hcctv" + System.currentTimeMillis())
            } else {
                reply("This TV has no text-to-speech voice. Send a voice note instead.")
            }
        }
    }

    private fun setArmMode(m: String) {
        app.armMode = m
        Store.saveApp(this, app)
        showBanner("Alert mode: ${app.armLabel}", 0xE63B9CFF.toInt(), 4000)
    }

    /** Text with cameras, alert mode and hard disk (hard disk is read in the background). */
    private fun statusText(done: (String) -> Unit) {
        val api = isapi
        val total = profile.names.size
        val off = offline.map { camLabel(it) }
        val head = "🏠 ${profile.label} · " + SimpleDateFormat("dd MMM HH:mm", Locale.US).format(Date()) + "\n" +
            "Alert mode: ${app.armLabel}" + (if (app.isNight()) " · night now" else "") + "\n" +
            "Radar: ${radarCfg.modeLabel}" + (if (radarCfg.active()) " · watching" else "") + "\n" +
            "Cameras online: ${total - off.size} / $total" + (if (off.isNotEmpty()) "\nOffline: " + off.joinToString() else "")
        Thread {
            val hdd = try { api?.let { hddList(it) }?.joinToString("\n") ?: "" } catch (_: Exception) { "HDD: not available" }
            handler.post { done(head + if (hdd.isNotBlank()) "\n$hdd" else "") }
        }.start()
    }

    private fun sendSummary(force: Boolean) {
        val since = System.currentTimeMillis() - 24 * 3600 * 1000L
        val ev = EventLog.list(this, profile.id).filter { it.time >= since }
        val byCam = ev.groupBy { it.cam }.entries.sortedByDescending { it.value.size }
        val lines = if (byCam.isEmpty()) "No alerts in the last 24 hours." else byCam.joinToString("\n") { (cam, l) ->
            "${camLabel(cam)}: " + l.groupBy { it.type }.entries.joinToString(", ") { "${it.value.size} ${it.key.lowercase()}" }
        }
        statusText { st ->
            reply("☀ Daily summary (last 24 h)\n$lines\n\n$st")
        }
        if (!force) getSharedPreferences("store", MODE_PRIVATE).edit().putString("lastSummary", dayKey()).apply()
    }

    private fun dayKey() = SimpleDateFormat("yyyyMMdd", Locale.US).format(Date())

    private fun sendBackupToTelegram(chat: String = "") {
        val a = app
        val text = Backup.export(this)
        val to = chat.ifBlank { Telegram.chats(a.tgChat).firstOrNull() ?: return }
        Thread {
            try {
                Telegram.sendDocument(a.tgToken, to, text.toByteArray(), Backup.fileName(),
                    "Home CCTV settings backup. Send this file back to the bot to restore.", "application/json")
            } catch (e: Exception) {
                handler.post { showBanner("Telegram error: ${e.message}", 0xE6DC2626.toInt(), 6000) }
            }
        }.start()
    }

    private fun onBackupReceived(bytes: ByteArray) {
        if (!Backup.restore(this, String(bytes))) {
            reply("That file is not a Home CCTV backup.")
            return
        }
        reply("✅ Settings restored. The app is restarting.")
        ownNav = true
        recreate()
    }

    private fun scheduledPhotos() {
        val api = isapi ?: return
        val a = app
        val cams = if (a.schedCams.trim().lowercase() in listOf("", "all")) st.visible()
        else a.schedCams.split(',', ' ', ';').mapNotNull { it.trim().removePrefix("d").removePrefix("D").toIntOrNull()?.minus(1) }
            .filter { it in profile.names.indices }
        val items = cams.map { Triple(it, camLabel(it), profile.ch(it)) }
        Thread {
            for ((cam, label, ch) in items) {
                val jpeg = try { api.snapshot(ch) } catch (_: Exception) { null }
                for (chat in Telegram.chats(a.tgChat)) try {
                    Telegram.sendPhoto(a.tgToken, chat, "🕖 Scheduled photo · $label · " +
                        SimpleDateFormat("HH:mm", Locale.US).format(Date()), jpeg, Telegram.alertButtons(cam))
                } catch (_: Exception) {}
            }
        }.start()
    }

    /** Sunday report: alerts per camera, busiest hours, offline events, hard disk. */
    private fun sendWeekly() {
        val since = System.currentTimeMillis() - 7 * 24 * 3600 * 1000L
        val ev = EventLog.list(this, profile.id).filter { it.time >= since }
        val alerts = ev.filter { it.type != "Offline" }
        val byCam = alerts.groupBy { it.cam }.entries.sortedByDescending { it.value.size }
        val hourFmt = SimpleDateFormat("HH", Locale.US)
        val busiest = alerts.groupBy { hourFmt.format(Date(it.time)) }.entries.sortedByDescending { it.value.size }.take(3)
        val offline = ev.filter { it.type == "Offline" }.groupBy { it.cam }
        val sb = StringBuilder("📅 Weekly report (last 7 days) · ${profile.label}\n\n")
        sb.append("Alerts: ${alerts.size}\n")
        if (byCam.isEmpty()) sb.append("No alerts this week.\n")
        byCam.forEach { (cam, l) -> sb.append("• ${camLabel(cam)}: ${l.size}\n") }
        if (busiest.isNotEmpty()) sb.append("\nBusiest hours: " + busiest.joinToString(", ") { "${it.key}:00 (${it.value.size})" } + "\n")
        sb.append("\nOffline events: " + (if (offline.isEmpty()) "none" else offline.entries.joinToString(", ") { "${camLabel(it.key)} ×${it.value.size}" }) + "\n")
        replyChat = ""
        statusText { st -> reply(sb.toString() + "\n" + st) }
    }

    private fun showAlertCamsDialog() {
        val all = profile.names.indices.toList()
        val labels = all.map { camLabel(it) }.toTypedArray()
        val checked = all.map { it !in profile.noAlert }.toBooleanArray()
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Cameras that send alerts")
            .setMultiChoiceItems(labels, checked) { _, w, on -> checked[w] = on }
            .setPositiveButton("Save") { _, _ ->
                profile.noAlert = all.filter { !checked[it] }.toMutableList()
                Store.updateActive(this, profile)
                toast("Saved: ${all.count { checked[it] }} of ${all.size} cameras send alerts")
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    // ================================================================ every minute: summary, hard disk, dim

    private var lastHddCheck = System.currentTimeMillis()

    private val minuteTick: Runnable = object : Runnable {
        override fun run() {
            if (!started) return
            val now = System.currentTimeMillis()
            // daily Telegram summary (within 2 hours after the chosen time, once a day)
            val sm = app.summaryMinutes()
            if (app.summaryOn && app.telegramReady && sm != null) {
                val c = java.util.Calendar.getInstance()
                val n = c.get(java.util.Calendar.HOUR_OF_DAY) * 60 + c.get(java.util.Calendar.MINUTE)
                val sent = getSharedPreferences("store", MODE_PRIVATE).getString("lastSummary", "")
                if (n >= sm && n < sm + 120 && sent != dayKey()) { replyChat = ""; sendSummary(force = false) }
            }
            if (app.telegramReady) {
                val c = java.util.Calendar.getInstance()
                val n = c.get(java.util.Calendar.HOUR_OF_DAY) * 60 + c.get(java.util.Calendar.MINUTE)
                val sp = getSharedPreferences("store", MODE_PRIVATE)
                // scheduled photos (e.g. 07:00, 19:00)
                for ((t, m) in app.schedMinutes()) {
                    if (n >= m && n < m + 10 && sp.getString("sched_$t", "") != dayKey()) {
                        sp.edit().putString("sched_$t", dayKey()).apply()
                        scheduledPhotos()
                    }
                }
                // weekly report on Sunday at the summary time
                val wm = sm ?: 8 * 60
                if (app.weeklyOn && c.get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.SUNDAY &&
                    n >= wm && n < wm + 120 && sp.getString("lastWeekly", "") != dayKey()) {
                    sp.edit().putString("lastWeekly", dayKey()).apply()
                    sendWeekly()
                }
            }
            // hard disk every 6 hours
            if (now - lastHddCheck > 6 * 3600 * 1000L) {
                lastHddCheck = now
                checkHdd()
            }
            // dim the screen at night when nobody uses the remote for 5 minutes
            if (app.dimNight && app.isNight(now) && now - lastInputAt > 5 * 60000L &&
                !(Build.VERSION.SDK_INT >= 24 && isInPictureInPictureMode)) {
                dimView?.visibility = View.VISIBLE
            }
            handler.postDelayed(this, 30000)
        }
    }

    private fun undim() {
        lastInputAt = System.currentTimeMillis()
        dimView?.visibility = View.GONE
    }

    // ================================================================ frozen-stream watchdog

    private val watchdogTick: Runnable = object : Runnable {
        override fun run() {
            if (!started) return
            val now = System.currentTimeMillis()
            for ((mp, w) in watches.entries.toList()) {
                val t = try { if (mp.isPlaying) mp.time else -1L } catch (_: Exception) { -1L }
                if (t < 0) continue
                if (t != w.lastTime) {
                    w.lastTime = t
                    w.changedAt = now
                } else if (now - w.changedAt > 20000) {
                    // same frame for 20 seconds: reconnect this camera
                    w.changedAt = now
                    w.lastTime = -1
                    try { w.restart() } catch (_: Exception) {}
                    continue
                }
                // broken grey picture for 2 checks in a row (20 s): reconnect this camera
                val v = w.video
                if (v != null && visible) {
                    if (looksBrokenGrey(v)) {
                        w.greyCount++
                        if (w.greyCount >= 2) {
                            w.greyCount = 0
                            w.changedAt = now
                            w.lastTime = -1
                            try { w.restart() } catch (_: Exception) {}
                        }
                    } else w.greyCount = 0
                }
            }
            handler.postDelayed(this, 10000)
        }
    }

    private fun findTexture(v: View): android.view.TextureView? {
        if (v is android.view.TextureView) return v
        if (v is android.view.ViewGroup) for (i in 0 until v.childCount) findTexture(v.getChildAt(i))?.let { return it }
        return null
    }

    /**
     * A broken stream shows an almost flat light-grey picture with a few dots.
     * Checks a tiny copy of the box: very little detail, grey, no colour.
     */
    private fun looksBrokenGrey(box: View): Boolean {
        val tv = findTexture(box) ?: return false
        if (!tv.isAvailable) return false
        val bmp = try { tv.getBitmap(48, 27) } catch (_: Exception) { null } ?: return false
        try {
            val px = IntArray(48 * 27)
            bmp.getPixels(px, 0, 48, 0, 0, 48, 27)
            var sum = 0.0
            var sum2 = 0.0
            var chroma = 0.0
            for (c in px) {
                val r = (c shr 16) and 255
                val g = (c shr 8) and 255
                val b = c and 255
                val y = 0.299 * r + 0.587 * g + 0.114 * b
                sum += y
                sum2 += y * y
                chroma += maxOf(r, g, b) - minOf(r, g, b)
            }
            val n = px.size
            val mean = sum / n
            val sd = Math.sqrt(maxOf(0.0, sum2 / n - mean * mean))
            val col = chroma / n
            return mean in 110.0..235.0 && sd < 14.0 && col < 12.0
        } finally {
            bmp.recycle()
        }
    }

    // ================================================================ PTZ

    private fun startPtzMode() {
        ptzMode = true
        resetZoom()
        fullHint.text = "PTZ  ·  arrows = turn camera  ·  CH+ / CH− = zoom  ·  BACK = exit PTZ"
    }

    private fun stopPtzMode() {
        ptzMode = false
        val cam = current
        if (cam >= 0) ptzSend(cam, 0, 0, 0)
        fullHint.text = "◀ ▶ change camera   ·   hold OK = menu   ·   BACK = grid"
    }

    private var ptzErrorShown = false

    private fun ptzSend(cam: Int, pan: Int, tilt: Int, zoom: Int) {
        val ctl = CameraControl(profile, cam)
        ptzExec.execute {
            try {
                ctl.ptz(pan, tilt, zoom)
            } catch (e: Exception) {
                handler.post {
                    if (!ptzErrorShown) {
                        ptzErrorShown = true
                        showBanner("PTZ not available on this camera (${e.message})", 0xE6DC2626.toInt(), 5000)
                    }
                }
            }
        }
    }

    // ================================================================ camera picture & light

    private fun showCameraSettings(cam: Int) {
        val ctl = CameraControl(profile, cam)
        if (profile.camIp(cam).isBlank()) {
            toast("Camera IP unknown. Open Settings and press \"Load cameras and names from the NVR\".")
            return
        }
        val items = listOf<Pair<String, () -> Unit>>(
            "Day / night: Auto" to { camAction(cam) { ctl.setDayNight("auto"); "Day / night: Auto" } },
            "Day / night: Always colour (day)" to { camAction(cam) { ctl.setDayNight("day"); "Always colour" } },
            "Day / night: Always black & white (night)" to { camAction(cam) { ctl.setDayNight("night"); "Always black & white" } },
            "Light: Smart (on with motion)" to { camAction(cam) { ctl.setLight("eventIntelligence"); "Light: smart" } },
            "Light: White light (colour at night)" to { camAction(cam) { ctl.setLight("colorVuWhiteLight"); "Light: white" } },
            "Light: Infrared" to { camAction(cam) { ctl.setLight("irLight"); "Light: infrared" } },
            "Light: Off" to { camAction(cam) { ctl.setLight("close"); "Light: off" } },
            "Brightness +" to { camAction(cam, again = true) { "Brightness " + ctl.changeColour("brightnessLevel", 10) } },
            "Brightness −" to { camAction(cam, again = true) { "Brightness " + ctl.changeColour("brightnessLevel", -10) } },
            "Contrast +" to { camAction(cam, again = true) { "Contrast " + ctl.changeColour("contrastLevel", 10) } },
            "Contrast −" to { camAction(cam, again = true) { "Contrast " + ctl.changeColour("contrastLevel", -10) } },
            "Colour +" to { camAction(cam, again = true) { "Colour " + ctl.changeColour("saturationLevel", 10) } },
            "Colour −" to { camAction(cam, again = true) { "Colour " + ctl.changeColour("saturationLevel", -10) } }
        )
        dialogItems("Camera picture & light · ${camLabel(cam)}", items)
    }

    private fun camAction(cam: Int, again: Boolean = false, work: () -> String) {
        Thread {
            val msg = try { "✓ " + work() } catch (e: Exception) { "Not changed: ${e.message}" }
            handler.post {
                showBanner(msg, if (msg.startsWith("✓")) 0xE622C55E.toInt() else 0xE6DC2626.toInt(), 3500)
                if (again && msg.startsWith("✓")) showCameraSettings(cam)
            }
        }.start()
    }

    // ================================================================ picture in picture

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (ownNav || !started || !app.pipOnLeave || Build.VERSION.SDK_INT < 26) return
        if (!packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE)) return
        val cam = if (current >= 0) current else (st.mainOrFirst() ?: return)
        closePanel()
        if (current < 0) {
            pipFromGrid = true
            showFull(cam)
        }
        try {
            enterPictureInPictureMode(
                android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(16, 9)).build()
            )
        } catch (_: Exception) {
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        fullHint.visibility = if (isInPictureInPictureMode) View.GONE else View.VISIBLE
        banner.visibility = View.GONE
        if (!isInPictureInPictureMode && pipFromGrid && started) {
            pipFromGrid = false
            backToGrid()
        }
    }

    private val alertEnd = Runnable {
        if (alertCam >= 0) {
            alertCam = -1
            if (current < 0 && started) {
                if (st.split > 0) updateTileBadges() else rebuild()
            }
        }
    }

    private fun onStatus(s: Map<Int, Boolean>) {
        if (!started) return
        val newOff = HashSet<Int>()
        profile.names.indices.forEach { i -> if (s[profile.ch(i)] == false) newOff.add(i) }
        val gone = newOff - offline
        offline.clear()
        offline.addAll(newOff)
        updateTileBadges()
        if (app.offlineAlert && gone.isNotEmpty()) {
            showBanner("⚠  Camera offline: " + gone.joinToString { camLabel(it) }, 0xE6DC2626.toInt(), 10000)
            gone.forEach { EventLog.add(this, profile.id, it, "Offline") }
            if (app.telegramAllowed())
                sendTelegramText("⚠ Camera offline: " + gone.joinToString { camLabel(it) } + " · ${profile.label}")
        }
    }

    private val hideBanner = Runnable { banner.visibility = View.GONE }

    private fun showBanner(text: String, color: Int, ms: Long) {
        banner.text = text
        banner.setBackgroundColor(color)
        banner.visibility = View.VISIBLE
        handler.removeCallbacks(hideBanner)
        handler.postDelayed(hideBanner, ms)
    }

    // ================================================================ grid layout

    private fun rebuild() {
        if (!visible) return
        stopGrid()
        buildGrid()
        startGrid()
        updateModeLabel()
    }

    private fun updateModeLabel() {
        val parts = ArrayList<String>()
        parts.add(if (st.split > 0) "${st.split} box layout" else if (st.focus) "Large-view layout" else "Grid layout")
        if (st.hidden.isNotEmpty()) parts.add("${st.hidden.size} hidden")
        if (offline.isNotEmpty()) parts.add("${offline.size} offline")
        if (moveCam >= 0) parts.add("MOVE: ${profile.names[moveCam]} → choose a place and press OK")
        modeLabel.text = parts.joinToString("  ·  ")
        modeLabel.setTextColor(if (moveCam >= 0) 0xFFF59E0B.toInt() else 0xFF9AA6B5.toInt())
    }

    private fun lp(row: Int, rowSpan: Int, col: Int, colSpan: Int): GridLayout.LayoutParams {
        val p = GridLayout.LayoutParams(GridLayout.spec(row, rowSpan, 1f), GridLayout.spec(col, colSpan, 1f))
        p.width = 0
        p.height = 0
        // boxes touch, with a thin line between them (like the NVR's own screen)
        p.setMargins(1, 1, 1, 1)
        return p
    }

    /** Labels (LIVE, D1, name) show for a few seconds, then fade away. */
    private fun showLabels() {
        for (t in camTiles) {
            for (id in intArrayOf(R.id.badges, R.id.name)) {
                val v = t.view.findViewById<View>(id) ?: continue
                v.animate().cancel()
                v.alpha = 1f
                v.animate().alpha(0f).setStartDelay(4000).setDuration(800).start()
            }
        }
    }

    private fun buildGrid() {
        gridView.removeAllViews()
        camTiles.clear()
        settingsTile = null
        if (st.split > 0) {
            buildSplit()
        } else {
            buildAuto()
        }
        showLabels()
        val want = if (moveCam >= 0) moveCam else lastFocusCam
        (camTiles.firstOrNull { it.cam == want }?.view ?: camTiles.firstOrNull()?.view ?: gridView.getChildAt(0))?.requestFocus()
    }

    /** Cells of a Hikvision style split: (row, rowSpan, col, colSpan), grid size k x k. */
    private fun splitCells(n: Int): Pair<Int, List<IntArray>> = when (n) {
        1 -> 1 to listOf(intArrayOf(0, 1, 0, 1))
        6 -> 3 to listOf(
            intArrayOf(0, 2, 0, 2), intArrayOf(0, 1, 2, 1), intArrayOf(1, 1, 2, 1),
            intArrayOf(2, 1, 0, 1), intArrayOf(2, 1, 1, 1), intArrayOf(2, 1, 2, 1)
        )
        8 -> 4 to (listOf(intArrayOf(0, 3, 0, 3)) +
            (0..2).map { intArrayOf(it, 1, 3, 1) } + (0..3).map { intArrayOf(3, 1, it, 1) })
        else -> {
            val k = when (n) { 4 -> 2; 9 -> 3; else -> 4 }
            k to (0 until k * k).map { intArrayOf(it / k, 1, it % k, 1) }
        }
    }

    private fun buildSplit() {
        val (k, cells) = splitCells(st.split)
        gridView.columnCount = k
        gridView.rowCount = k
        val bigFirst = st.split == 6 || st.split == 8 || st.split == 1
        cells.forEachIndexed { slot, c ->
            val params = lp(c[0], c[1], c[2], c[3])
            val cam = st.slots.getOrNull(slot) ?: -1
            if (cam in profile.names.indices && cam !in st.hidden) {
                addCamTile(cam, params, big = bigFirst && slot == 0 || st.split == 4 && false, slot = slot)
            } else {
                addEmptyTile(slot, params)
            }
        }
    }

    private fun buildAuto() {
        val list = st.displayList(alertCam)
        if (list.isEmpty()) {
            gridView.columnCount = 1
            gridView.rowCount = 1
            gridView.addView(TextView(this).apply {
                layoutParams = lp(0, 1, 0, 1)
                text = "No cameras to show.\nUse ☰ Menu › Show / hide cameras."
                setTextColor(0xFF9AA6B5.toInt())
                textSize = 18f
                gravity = android.view.Gravity.CENTER
                isFocusable = true
            })
            return
        }
        val focusLayout = list.size >= 2 && (st.focus || alertCam in st.visible())
        if (focusLayout) {
            // one big camera + small ones in the right column and bottom row
            val others = list.drop(1)
            var k = 3
            while (2 * k - 1 < others.size) k++
            gridView.columnCount = k
            gridView.rowCount = k
            addCamTile(list[0], lp(0, k - 1, 0, k - 1), big = true, slot = -1)
            val slots = ArrayList<Pair<Int, Int>>()
            for (r in 0 until k - 1) slots.add(r to k - 1)
            for (c in 0 until k) slots.add(k - 1 to c)
            var s = 0
            for (cam in others) {
                val (r, c) = slots[s++]
                addCamTile(cam, lp(r, 1, c, 1), big = false, slot = -1)
            }
            while (s < slots.size) {
                val (er, ec) = slots[s++]
                gridView.addView(View(this).apply { layoutParams = lp(er, 1, ec, 1) })
            }
        } else {
            val total = list.size
            val cols = when {
                total <= 1 -> 1
                total <= 4 -> 2
                total <= 9 -> 3
                total <= 16 -> 4
                else -> 5
            }
            val rows = (total + cols - 1) / cols
            gridView.columnCount = cols
            gridView.rowCount = rows
            list.forEachIndexed { i, cam -> addCamTile(cam, lp(i / cols, 1, i % cols, 1), big = total == 1, slot = -1) }
            for (e in total until rows * cols) {
                gridView.addView(View(this).apply { layoutParams = lp(e / cols, 1, e % cols, 1) })
            }
        }
    }

    private fun addEmptyTile(slot: Int, params: GridLayout.LayoutParams) {
        val tile = layoutInflater.inflate(R.layout.tile_empty, gridView, false)
        tile.layoutParams = params
        tile.findViewById<TextView>(R.id.slotNo).text = "Box ${slot + 1}"
        tile.setOnClickListener {
            if (moveCam >= 0) {
                val from = st.slots.indexOf(moveCam)
                if (from >= 0) st.slots[from] = -1
                st.putInSlot(slot, moveCam)
                st.save(this, profile.id)
                lastFocusCam = moveCam
                moveCam = -1
                rebuild()
            } else pickCameraForSlot(slot)
        }
        tile.setOnDragListener { v, e ->
            when (e.action) {
                DragEvent.ACTION_DRAG_ENTERED -> v.isActivated = true
                DragEvent.ACTION_DRAG_EXITED -> v.isActivated = false
                DragEvent.ACTION_DROP -> {
                    v.isActivated = false
                    val from = (e.localState as? Int) ?: return@setOnDragListener false
                    val j = st.slots.indexOf(from)
                    if (j >= 0) st.slots[j] = -1
                    st.putInSlot(slot, from)
                    st.save(this, profile.id)
                    handler.post { rebuild() }
                }
                DragEvent.ACTION_DRAG_ENDED -> v.isActivated = false
            }
            true
        }
        gridView.addView(tile)
    }

    private fun pickCameraForSlot(slot: Int) {
        val labels = profile.names.indices.map { c ->
            val j = st.slots.indexOf(c)
            camLabel(c) + when {
                j == slot -> "   ✓ here"
                j >= 0 -> "   (Box ${j + 1})"
                c in st.hidden -> "   (hidden)"
                else -> ""
            }
        }.toTypedArray()
        val items = labels.toMutableList()
        if (st.slots.getOrNull(slot) ?: -1 >= 0) items.add("— Clear this box")
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Box ${slot + 1}: which camera?")
            .setItems(items.toTypedArray()) { _, w ->
                if (w < profile.names.size) st.putInSlot(slot, w) else st.slots[slot] = -1
                st.save(this, profile.id)
                rebuild()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun addCamTile(cam: Int, params: GridLayout.LayoutParams, big: Boolean, slot: Int) {
        val tile = layoutInflater.inflate(R.layout.tile_camera, gridView, false)
        tile.layoutParams = params
        tile.findViewById<TextView>(R.id.ch).text = "D${cam + 1}"
        tile.findViewById<TextView>(R.id.name).text = profile.names[cam]
        tile.findViewById<View>(R.id.mainBadge).visibility = if (big) View.VISIBLE else View.GONE
        if (slot >= 0) tile.findViewById<TextView>(R.id.ch).text = "D${cam + 1} · Box ${slot + 1}"

        tile.setOnClickListener { onTileClick(cam) }
        tile.setOnLongClickListener { v ->
            if (v.isInTouchMode) startDrag(v, cam) else showCamMenu(cam, slot)
            true
        }
        tile.setOnKeyListener { _, keyCode, event ->
            if (keyCode == KeyEvent.KEYCODE_MENU && event.action == KeyEvent.ACTION_UP) {
                showCamMenu(cam, slot); true
            } else false
        }
        tile.setOnFocusChangeListener { _, has -> if (has) lastFocusCam = cam }
        tile.setOnDragListener { v, e -> onTileDrag(v, e, cam) }

        gridView.addView(tile)
        // the big tile gets the HD main stream, small tiles the light sub stream
        camTiles.add(Tile(cam, tile, tile.findViewById(R.id.video), sub = !(big && app.bigHd), slot = slot))
        applyBadges(camTiles.last())
    }

    private fun applyBadges(t: Tile) {
        t.view.findViewById<View>(R.id.moveMark).visibility = if (t.cam == moveCam) View.VISIBLE else View.GONE
        t.view.findViewById<View>(R.id.alertMark).visibility = if (t.cam == alertCam) View.VISIBLE else View.GONE
        val off = t.view.findViewById<TextView>(R.id.statusLabel)
        if (t.cam in offline) {
            off.text = "OFFLINE"
            off.visibility = View.VISIBLE
        } else if (off.text == "OFFLINE") {
            off.visibility = View.GONE
        }
    }

    private fun updateTileBadges() {
        camTiles.forEach { applyBadges(it) }
        updateModeLabel()
    }

    private fun addSettingsTile(params: GridLayout.LayoutParams) {
        val tile = layoutInflater.inflate(R.layout.tile_settings, gridView, false)
        tile.layoutParams = params
        tile.setOnClickListener { if (moveCam >= 0) cancelMove() else showMainMenu() }
        gridView.addView(tile)
        settingsTile = tile
    }

    // ================================================================ tile actions

    private fun onTileClick(cam: Int) {
        if (moveCam >= 0) {
            st.swap(moveCam, cam)
            st.save(this, profile.id)
            lastFocusCam = moveCam
            moveCam = -1
            rebuild()
        } else {
            showFull(cam)
        }
    }

    private fun startMove(cam: Int) {
        moveCam = cam
        lastFocusCam = cam
        updateTileBadges()
        toast("Move to the new position with the arrows and press OK. BACK = cancel")
    }

    private fun cancelMove() {
        moveCam = -1
        updateTileBadges()
    }

    private fun makeMain(cam: Int) {
        st.main = cam
        st.focus = true
        st.save(this, profile.id)
        lastFocusCam = cam
        if (current < 0) rebuild()
    }

    private fun hideCam(cam: Int) {
        st.hide(cam)
        st.save(this, profile.id)
        if (lastFocusCam == cam) lastFocusCam = -1
        rebuild()
        toast("${profile.names[cam]} hidden. Bring it back from ☰ Menu › Show / hide cameras.")
    }

    private fun dialogItems(title: String, items: List<Pair<String, () -> Unit>>) {
        AlertDialog.Builder(this, dlgTheme)
            .setTitle(title)
            .setItems(items.map { it.first }.toTypedArray()) { _, w -> items[w].second() }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun askText(title: String, initial: String, onOk: (String) -> Unit) {
        val et = EditText(this).apply { setText(initial); setSelection(initial.length); setSingleLine() }
        AlertDialog.Builder(this, dlgTheme)
            .setTitle(title)
            .setView(et)
            .setPositiveButton("OK") { _, _ ->
                val v = et.text.toString().trim()
                if (v.isNotEmpty()) onOk(v)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showCamMenu(cam: Int, slot: Int = -1) {
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("Full screen" to { showFull(cam) })
        if (st.split > 0 && slot >= 0) {
            items.add("Change camera in this box" to { pickCameraForSlot(slot) })
            if ((st.split == 6 || st.split == 8) && slot != 0) items.add("Move to the large box" to {
                val big = st.slots[0]
                st.slots[0] = cam
                st.slots[slot] = big
                st.save(this, profile.id)
                rebuild()
            })
            items.add("Move" to { startMove(cam) })
            items.add("Clear this box" to { st.slots[slot] = -1; st.save(this, profile.id); rebuild() })
        } else {
            val isBig = st.focus && st.mainOrFirst() == cam && st.visible().size >= 2
            if (!isBig) items.add("Show large" to { makeMain(cam) })
            items.add("Move" to { startMove(cam) })
        }
        items.add("Snapshot" to { snapshot(cam) })
        items.add("Recordings" to { openPlayback(cam, -1L) })
        items.add((if (cam in profile.hdCams) "Stream: HD (main) ✓ · switch to light" else "Stream: light · switch to HD (fixes grey picture)") to {
            if (cam in profile.hdCams) profile.hdCams.remove(cam) else profile.hdCams.add(cam)
            Store.updateActive(this, profile)
            rebuild()
        })
        items.add("🛰 Set radar zone (${radarCfg.zones(profile.id).count { it.cam == cam }})" to { camRadarMenu(cam) })
        items.add("Camera picture & light" to { showCameraSettings(cam) })
        items.add("Rename" to { rename(cam) })
        items.add("Hide" to { hideCam(cam) })
        dialogItems(camLabel(cam), items)
    }

    private fun showMainMenu() = openPanel()

    // ================================================================ side menu (like the NVR's)

    private fun openPanel() {
        menuItems.removeAllViews()
        fun add(icon: String, text: String, action: () -> Unit) {
            val tv = layoutInflater.inflate(R.layout.menu_item, menuItems, false) as TextView
            tv.id = View.generateViewId()
            tv.text = "$icon    $text"
            tv.setOnClickListener { closePanel(); action() }
            menuItems.addView(tv)
        }
        add("▦", "Screen layout (1 / 4 / 6 / 8 / 9 / 16)") { showLayoutPicker() }
        add("⟳", "Auto rotate (every ${app.tourSec} sec)") { startTour() }
        add("★", "Layout presets") { showPresets() }
        add("▶", "Recording / Playback") { openPlayback(-1, -1L) }
        add("⚠", "Alerts list") { showEvents() }
        add("◐", "Show / hide cameras") { showUnhideDialog() }
        add("◑", "Picture enhance: " + (if (app.enhance) "ON" else "OFF")) {
            app.enhance = !app.enhance
            Store.saveApp(this, app)
            toast(if (app.enhance) "Picture enhance ON: more contrast and colour (all boxes + full screen)" else "Picture enhance OFF")
            if (current >= 0) showFull(current) else rebuild()
        }
        add("▣", "Large box quality: " + (if (app.bigHd) "HD" else "Normal (light, smooth)")) {
            app.bigHd = !app.bigHd
            Store.saveApp(this, app)
            toast(if (app.bigHd) "Large box uses the HD stream" else "Large box uses the light stream: smoother, slightly less sharp")
            rebuild()
        }
        add("HD", "HD in all boxes: " + (if (app.hdGrid) "ON" else "OFF")) {
            app.hdGrid = !app.hdGrid
            Store.saveApp(this, app)
            toast(if (app.hdGrid) "HD stream in every box. If the TV stutters, turn this OFF." else "Small boxes use the light stream (smoother)")
            rebuild()
        }
        add("▤", "Small boxes decoding: " + (if (app.swSmall) "Software (stable)" else "Hardware")) {
            app.swSmall = !app.swSmall
            Store.saveApp(this, app)
            toast(if (app.swSmall) "Small boxes now decoded in software: no more grey pictures with dots" else "Small boxes use the hardware decoder")
            rebuild()
        }
        add("↻", "Refresh all cameras") { subFailed.clear(); rebuild() }
        add("ℹ", "NVR status (HDD, model)") { showNvrInfo() }
        val profiles = Store.profiles(this)
        if (profiles.size > 1) add("⇄", "Switch NVR (${profile.label})") { switchNvr(profiles) }
        if (app.pin.isNotEmpty()) add("■", "Lock now") { lockNow() }
        add("⚑", "Cameras that send alerts (${profile.names.size - profile.noAlert.count { it in profile.names.indices }} / ${profile.names.size})") { showAlertCamsDialog() }
        add("👤", "Alert filter: " + when (app.personFilter) { "person" -> "people only"; "person_vehicle" -> "people + vehicles"; else -> "all motion" }) {
            val opts = listOf("off" to "All motion (no filter)", "person" to "People only", "person_vehicle" to "People + vehicles")
            dialogItems("Alert only when the picture shows…", opts.map { (k, l) ->
                ((if (k == app.personFilter) "✓  " else "     ") + l) to {
                    app.personFilter = k
                    Store.saveApp(this, app)
                    if (k != "off" && detector() == null) toast("Person detection is not available on this TV; all motion will alert")
                }
            })
        }
        add("◎", "Alert mode: ${app.armLabel}") {
            val modes = listOf("auto", "away", "home")
            val labels = listOf(
                "Auto · follow the night schedule",
                "Away · alerts all day (nobody home)",
                "Home · alerts off"
            ).mapIndexed { i, l -> (if (modes[i] == app.armMode) "✓  " else "     ") + l }
            dialogItems("Alert mode", labels.mapIndexed { i, l -> l to { setArmMode(modes[i]) } })
        }
        add("☾", "Night mode ${app.nightStart}–${app.nightEnd}" + (if (app.isNight()) "  (now ON)" else "") +
            (if (app.telegramReady) "  ·  Telegram ON" else "")) { openOwn(Intent(this, SettingsActivity::class.java)) }
        add("🛰", "Radar zones & siren · ${radarCfg.modeLabel}") { radarMenu() }
        add("📱", "Set up Telegram & WhatsApp with your phone (QR)") { showPhoneSetup() }
        add("⚙", "Settings") { openOwn(Intent(this, SettingsActivity::class.java)) }
        add("⏻", "Exit completely (stop alerts + Telegram)") { exitCompletely() }
        add("✕", "Close menu") { }
        // keep the remote inside the menu while it is open
        for (i in 0 until menuItems.childCount) {
            val v = menuItems.getChildAt(i)
            v.nextFocusRightId = v.id
            v.nextFocusLeftId = v.id
            if (i == 0) v.nextFocusUpId = v.id
            if (i == menuItems.childCount - 1) v.nextFocusDownId = v.id
        }
        menuPanel.visibility = View.VISIBLE
        menuItems.getChildAt(0)?.requestFocus()
    }

    private fun closePanel() {
        if (menuPanel.visibility != View.VISIBLE) return
        menuPanel.visibility = View.GONE
        (camTiles.firstOrNull { it.cam == lastFocusCam }?.view ?: camTiles.firstOrNull()?.view ?: menuBtn).requestFocus()
    }

    private fun showLayoutPicker() {
        val opts = listOf(
            Triple("Auto · all cameras equal", 0, false),
            Triple("Auto · one large + small ones", 0, true),
            Triple("1 box (single camera)", 1, false),
            Triple("4 boxes (2×2)", 4, false),
            Triple("6 boxes (1 large + 5)", 6, false),
            Triple("8 boxes (1 large + 7)", 8, false),
            Triple("9 boxes (3×3)", 9, false),
            Triple("16 boxes (4×4)", 16, false)
        )
        val labels = opts.map { (l, n, f) ->
            val cur = if (n == 0) st.split == 0 && st.focus == f else st.split == n
            (if (cur) "✓  " else "     ") + l
        }.toTypedArray()
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Screen layout")
            .setItems(labels) { _, w ->
                val (_, n, f) = opts[w]
                if (n == 0) { st.split = 0; st.focus = f } else st.applySplit(n)
                st.save(this, profile.id)
                rebuild()
                if (n > 0) toast("OK on a box = full screen · hold OK = change the camera in that box")
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun lockNow() {
        unlocked = false
        stopAll()
        askPin { unlocked = true; startAll() }
    }

    private fun showNvrInfo() {
        val api = isapi ?: return
        val total = profile.names.size
        Toast.makeText(this, "Loading NVR information…", Toast.LENGTH_SHORT).show()
        Thread {
            val sb = StringBuilder()
            try {
                val x = api.getText("/ISAPI/System/deviceInfo")
                sb.append("Model:  ${Isapi.tag(x, "model") ?: "-"}\n")
                sb.append("Name:  ${Isapi.tag(x, "deviceName") ?: "-"}\n")
                sb.append("Firmware:  ${Isapi.tag(x, "firmwareVersion") ?: "-"} ${Isapi.tag(x, "firmwareReleasedDate") ?: ""}\n")
                sb.append("Serial:  ${Isapi.tag(x, "serialNumber") ?: "-"}\n")
            } catch (e: Exception) {
                sb.append("Device info not available (${e.message})\n")
            }
            sb.append("\nCameras:  ${total - offline.size} / $total online\n")
            try {
                val hdds = hddList(api)
                if (hdds.isEmpty()) sb.append("\nHDD:  no hard disk found\n")
                hdds.forEach { sb.append("\n$it") }
            } catch (e: Exception) {
                sb.append("\nHDD info not available (${e.message})\n")
            }
            handler.post {
                AlertDialog.Builder(this, dlgTheme)
                    .setTitle("NVR status · ${profile.label}")
                    .setMessage(sb.toString())
                    .setPositiveButton("OK", null)
                    .show()
            }
        }.start()
    }

    /** "HDD 1: ok · 3726 GB · khali 120 GB" lines; status ok/idle/standby is healthy. */
    private fun hddList(api: Isapi): List<String> {
        val x = api.getText("/ISAPI/ContentMgmt/Storage")
        return Isapi.blocks(x, "hdd").map { b ->
            val id = Isapi.tag(b, "id") ?: "?"
            val status = Isapi.tag(b, "status") ?: "?"
            val cap = (Isapi.tag(b, "capacity")?.toLongOrNull() ?: 0L) / 1024
            val free = (Isapi.tag(b, "freeSpace")?.toLongOrNull() ?: 0L) / 1024
            val ok = status.lowercase() in listOf("ok", "idle", "standby", "normal")
            (if (ok) "✓" else "⚠") + "  HDD $id:  $status  ·  $cap GB  ·  free $free GB"
        }
    }

    private fun checkHdd() {
        val api = isapi ?: return
        Thread {
            try {
                val bad = hddList(api).filter { it.startsWith("⚠") }
                if (bad.isNotEmpty()) handler.post {
                    showBanner("NVR hard disk problem:  " + bad.first().removePrefix("⚠").trim(), 0xE6DC2626.toInt(), 15000)
                    val sp = getSharedPreferences("store", MODE_PRIVATE)
                    if (app.telegramReady && sp.getString("lastHddAlert", "") != dayKey()) {
                        sp.edit().putString("lastHddAlert", dayKey()).apply()
                        sendTelegramText("🛑 NVR hard disk problem (${profile.label}):\n" + bad.joinToString("\n"))
                    }
                }
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun switchNvr(profiles: List<NvrProfile>) {
        val labels = profiles.map { "${it.label} · ${it.ip}" }
        dialogItems("Which NVR?", labels.mapIndexed { i, l ->
            l to {
                Store.setActive(this, i)
                // restart the screen with the other NVR (PIN stays unlocked)
                ownNav = true
                recreate()
            }
        })
    }

    private fun showUnhideDialog() {
        val all = profile.names.indices.toList()
        val labels = all.map { camLabel(it) }.toTypedArray()
        val checked = all.map { it !in st.hidden }.toBooleanArray()
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Which cameras to show?")
            .setMultiChoiceItems(labels, checked) { _, w, isChecked -> checked[w] = isChecked }
            .setPositiveButton("Save") { _, _ ->
                st.hidden.clear()
                all.forEach { if (!checked[it]) st.hidden.add(it) }
                st.save(this, profile.id)
                rebuild()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showPresets() {
        val names = ViewState.presetNames(this, profile.id)
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("+ Save current layout" to {
            askText("Preset name (e.g. Night, Day)", "") { n ->
                ViewState.savePreset(this, profile.id, n, st)
                toast("\"$n\" saved")
            }
        })
        names.forEach { n ->
            items.add("▶  $n" to {
                dialogItems(n, listOf(
                    "Apply this layout" to {
                        ViewState.loadPreset(this, profile.id, n, profile.names.size)?.let {
                            st = it
                            st.save(this, profile.id)
                            rebuild()
                        }
                        Unit
                    },
                    "Delete" to { ViewState.deletePreset(this, profile.id, n) }
                ))
            })
        }
        dialogItems("Layout presets", items)
    }

    private fun showEvents() {
        val ev = EventLog.list(this, profile.id)
        if (ev.isEmpty()) {
            toast("No alerts yet. While the app is running, NVR motion alerts will appear here.")
            return
        }
        val fmt = SimpleDateFormat("dd MMM  HH:mm:ss", Locale.US)
        val labels = ev.map { "${fmt.format(Date(it.time))}   ${it.type}  ·  ${camLabel(it.cam)}" }.toTypedArray()
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Alerts (select = open recording)")
            .setItems(labels) { _, w ->
                val e = ev[w]
                if (e.cam in profile.names.indices) openPlayback(e.cam, e.time - 20000)
            }
            .setNeutralButton("Clear list") { _, _ -> EventLog.clear(this, profile.id) }
            .setNegativeButton("Close", null)
            .show()
    }

    private fun openPlayback(cam: Int, time: Long) {
        stopTour()
        openOwn(Intent(this, PlaybackActivity::class.java).putExtra("cam", cam).putExtra("time", time))
    }

    private fun rename(cam: Int) {
        askText("New name · D${cam + 1}", profile.names[cam]) { n ->
            profile.names[cam] = n
            Store.updateActive(this, profile)
            if (current == cam) fullTitle.text = "D${cam + 1}  ·  $n"
            camTiles.firstOrNull { it.cam == cam }?.view?.findViewById<TextView>(R.id.name)?.text = n
            val api = isapi ?: return@askText
            Thread {
                val ok = try { api.rename(profile.ch(cam), n); true } catch (_: Exception) { false }
                handler.post { toast(if (ok) "Renamed in the app and on the NVR" else "Renamed in the app (the NVR did not accept the change)") }
            }.start()
        }
    }

    private fun snapshot(cam: Int) {
        val api = isapi ?: return
        Toast.makeText(this, "Taking snapshot…", Toast.LENGTH_SHORT).show()
        Thread {
            try {
                val bytes = api.snapshot(profile.ch(cam))
                val f = Snapshots.save(this, bytes, "D${cam + 1}")
                handler.post { askShare(f) }
            } catch (e: Exception) {
                handler.post { toast("Snapshot failed: ${e.message}") }
            }
        }.start()
    }

    private fun askShare(f: File) {
        AlertDialog.Builder(this, dlgTheme)
            .setTitle("Snapshot saved")
            .setMessage("Also saved in Gallery › Pictures › HomeCCTV.")
            .setPositiveButton("Share / WhatsApp") { _, _ ->
                try {
                    val uri = FileProvider.getUriForFile(this, "$packageName.files", f)
                    val i = Intent(Intent.ACTION_SEND).setType("image/jpeg")
                        .putExtra(Intent.EXTRA_STREAM, uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    openOwn(Intent.createChooser(i, "Send snapshot"))
                } catch (_: Exception) {
                    toast("No sharing app found on this device")
                }
            }
            .setNegativeButton("OK", null)
            .show()
    }

    // ================================================================ touch drag & drop

    private fun startDrag(v: View, cam: Int) {
        dragCam = cam
        val data = ClipData.newPlainText("cam", cam.toString())
        val shadow = View.DragShadowBuilder(v)
        if (Build.VERSION.SDK_INT >= 24) {
            v.startDragAndDrop(data, shadow, cam, 0)
        } else {
            @Suppress("DEPRECATION")
            v.startDrag(data, shadow, cam, 0)
        }
        v.alpha = 0.5f
    }

    private fun onTileDrag(v: View, e: DragEvent, cam: Int): Boolean {
        when (e.action) {
            DragEvent.ACTION_DRAG_STARTED -> return true
            DragEvent.ACTION_DRAG_ENTERED -> { if (cam != dragCam) v.isActivated = true; return true }
            DragEvent.ACTION_DRAG_EXITED -> { v.isActivated = false; return true }
            DragEvent.ACTION_DROP -> {
                v.isActivated = false
                val from = (e.localState as? Int) ?: return false
                if (from == cam) return false
                st.swap(from, cam)
                st.save(this, profile.id)
                lastFocusCam = from
                handler.post { rebuild() }
                return true
            }
            DragEvent.ACTION_DRAG_ENDED -> {
                v.isActivated = false
                v.alpha = 1f
                if (cam == dragCam) {
                    dragCam = -1
                    if (!e.result) handler.post { showCamMenu(cam, st.slots.indexOf(cam)) }
                }
                return true
            }
        }
        return true
    }

    // ================================================================ playback

    private fun play(mp: MediaPlayer, url: String, audio: Boolean, hd: Boolean = true) {
        val vlc = libVlc ?: return
        val media = Media(vlc, Uri.parse(url))
        // The TV has only a few hardware video decoders. With many boxes some broke and showed
        // grey with dots, so the small (light) streams are decoded in software by default and the
        // hardware decoder is kept for the large HD box and full screen.
        media.setHWDecoderEnabled(hd || !app.swSmall, false)
        // bigger buffers: stops stutter and broken pictures after a lost packet
        media.addOption(":network-caching=" + (if (hd) 1200 else 1000))
        media.addOption(":clock-jitter=0")
        media.addOption(":clock-synchro=0")
        media.addOption(":rtsp-tcp")
        if (!audio) media.addOption(":no-audio")
        // never show broken frames (grey with dots): keep the last good picture until a full one arrives
        media.addOption(":no-avcodec-corrupted")
        media.addOption(":avcodec-skip-idct=0")
        mp.media = media
        media.release()
        mp.play()
    }

    /** Clearer picture on the graphics chip (no extra work for the video decoder). */
    private fun applyEnhance(v: View, on: Boolean) {
        if (!on) {
            v.setLayerType(View.LAYER_TYPE_NONE, null)
            return
        }
        val c = 1.18f                      // contrast
        val t = (1f - c) * 128f + 6f       // keep mid grey, slightly brighter
        val cm = android.graphics.ColorMatrix(floatArrayOf(
            c, 0f, 0f, 0f, t,
            0f, c, 0f, 0f, t,
            0f, 0f, c, 0f, t,
            0f, 0f, 0f, 1f, 0f
        ))
        val sat = android.graphics.ColorMatrix().apply { setSaturation(1.25f) }
        cm.postConcat(sat)
        val paint = android.graphics.Paint().apply { colorFilter = android.graphics.ColorMatrixColorFilter(cm) }
        v.setLayerType(View.LAYER_TYPE_HARDWARE, paint)
    }

    private fun startGrid() {
        val vlc = libVlc ?: return
        fullView.visibility = View.GONE
        gridView.visibility = View.VISIBLE
        // the big (HD) box starts first so it gets the TV's hardware video decoder
        for (t in camTiles.sortedBy { if (it.sub) 1 else 0 }) {
            val mp = MediaPlayer(vlc)
            // TextureView: videos stay inside their own tile (no overlapping layers)
            mp.attachViews(t.video, null, false, true)
            mp.videoScale = MediaPlayer.ScaleType.SURFACE_FILL
            val status = t.view.findViewById<TextView>(R.id.statusLabel)
            // some cameras have the 2nd (sub) stream off or in a codec the TV can't play:
            // then use the main stream for that camera
            var useSub = t.sub && !app.hdGrid && t.cam !in subFailed && t.cam !in profile.hdCams
            applyEnhance(t.video, app.enhance)
            mp.setEventListener { ev ->
                when (ev.type) {
                    MediaPlayer.Event.Playing -> {
                        status.visibility = View.GONE
                        if (offline.remove(t.cam)) updateModeLabel()
                    }
                    MediaPlayer.Event.EncounteredError, MediaPlayer.Event.EndReached -> {
                        if (useSub) {
                            useSub = false
                            subFailed.add(t.cam)
                            status.text = "Connecting…"
                            handler.post { if (mp in gridPlayers) play(mp, profile.liveUrl(t.cam, sub = false), audio = false, hd = !useSub) }
                        } else {
                            status.text = "No signal · retrying…"
                            status.visibility = View.VISIBLE
                            handler.postDelayed({
                                if (mp in gridPlayers) play(mp, profile.liveUrl(t.cam, sub = useSub), audio = false, hd = !useSub)
                            }, 15000)
                        }
                    }
                }
            }
            play(mp, profile.liveUrl(t.cam, sub = useSub), audio = false, hd = !useSub)
            gridPlayers.add(mp)
            watches[mp] = Watch(-1, System.currentTimeMillis()) {
                play(mp, profile.liveUrl(t.cam, sub = useSub), audio = false, hd = !useSub)
            }.also { it.video = t.video }
        }
    }

    private fun stopGrid() {
        for (mp in gridPlayers) {
            watches.remove(mp)
            mp.setEventListener(null)
            mp.stop()
            mp.detachViews()
            mp.release()
        }
        gridPlayers.clear()
    }

    private fun showFull(cam: Int) {
        if (!visible) return
        val vlc = libVlc ?: return
        current = cam
        lastFocusCam = cam
        stopGrid()
        stopFull()
        // remove the grid completely so nothing of it shows behind the full-screen video
        gridView.removeAllViews()
        camTiles.clear()
        settingsTile = null
        gridView.visibility = View.GONE
        fullView.visibility = View.VISIBLE
        resetZoom()
        fullTitle.text = "D${cam + 1}  ·  ${profile.names[cam]}"
        fullHint.text = "◀ ▶ change camera   ·   hold OK = menu (zoom, snapshot, recordings)   ·   BACK = grid"
        val mp = MediaPlayer(vlc)
        mp.attachViews(fullVideo, null, false, true)
        mp.videoScale = MediaPlayer.ScaleType.SURFACE_BEST_FIT
        mp.setEventListener { ev ->
            when (ev.type) {
                MediaPlayer.Event.Playing -> mp.volume = if (audioOn) 100 else 0
                MediaPlayer.Event.EncounteredError, MediaPlayer.Event.EndReached -> {
                    showBanner("No signal · ${camLabel(cam)} · retrying…", 0xE6DC2626.toInt(), 4000)
                    handler.postDelayed({
                        if (fullPlayer === mp) play(mp, profile.liveUrl(cam, sub = false), audio = true)
                    }, 8000)
                }
            }
        }
        applyEnhance(fullVideo, app.enhance)
        play(mp, profile.liveUrl(cam, sub = false), audio = true)
        fullPlayer = mp
        watches[mp] = Watch(-1, System.currentTimeMillis()) { play(mp, profile.liveUrl(cam, sub = false), audio = true) }
        fullView.requestFocus()
    }

    private fun stopFull() {
        if (ptzMode) stopPtzMode()
        fullPlayer?.let {
            watches.remove(it)
            it.setEventListener(null)
            it.stop()
            it.detachViews()
            it.release()
        }
        fullPlayer = null
    }

    private fun backToGrid() {
        stopTour()
        current = -1
        resetZoom()
        stopFull()
        rebuild()
    }

    private fun showFullMenu() {
        val cam = current
        if (cam < 0) return
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("Zoom (arrows = move, OK = zoom more)" to {
            zoomMode = true
            setZoom(2f)
            fullHint.text = "ZOOM  ·  arrows = move  ·  OK = zoom more  ·  BACK = exit zoom"
        })
        items.add("Snapshot" to { snapshot(cam) })
        items.add("PTZ control (turn / zoom camera)" to { startPtzMode() })
        items.add("🛰 Set radar zone (${radarCfg.zones(profile.id).count { it.cam == cam }})" to { camRadarMenu(cam) })
        items.add("Camera picture & light" to { showCameraSettings(cam) })
        items.add((if (audioOn) "Mute sound" else "Sound on") to {
            audioOn = !audioOn
            fullPlayer?.volume = if (audioOn) 100 else 0
        })
        items.add("Recordings of this camera" to { openPlayback(cam, System.currentTimeMillis() - 10 * 60000L) })
        items.add("Show large in the grid" to { makeMain(cam); toast("This camera will show large in the grid") })
        items.add("Rename" to { rename(cam) })
        dialogItems(camLabel(cam), items)
    }

    // ================================================================ zoom

    private fun setZoom(z: Float) {
        zoom = z.coerceIn(1f, 5f)
        fullVideo.scaleX = zoom
        fullVideo.scaleY = zoom
        clampPan()
    }

    private fun pan(dx: Float, dy: Float) {
        fullVideo.translationX += dx
        fullVideo.translationY += dy
        clampPan()
    }

    private fun clampPan() {
        val mx = fullVideo.width * (zoom - 1f) / 2f
        val my = fullVideo.height * (zoom - 1f) / 2f
        fullVideo.translationX = fullVideo.translationX.coerceIn(-mx, mx)
        fullVideo.translationY = fullVideo.translationY.coerceIn(-my, my)
    }

    private fun cycleZoom() {
        val next = listOf(1.5f, 2f, 3f, 4f).firstOrNull { it > zoom + 0.01f }
        if (next == null) resetZoom() else setZoom(next)
    }

    private fun resetZoom() {
        zoomMode = false
        zoom = 1f
        fullVideo.scaleX = 1f
        fullVideo.scaleY = 1f
        fullVideo.translationX = 0f
        fullVideo.translationY = 0f
    }

    // ================================================================ auto rotate

    private fun startTour() {
        val list = st.displayList()
        if (list.isEmpty()) return
        tourOn = true
        showFull(list[0])
        showBanner("Auto rotate: every ${app.tourSec} sec  ·  any button = stop", 0xE63B9CFF.toInt(), 4000)
        handler.removeCallbacks(tourStep)
        handler.postDelayed(tourStep, app.tourSec * 1000L)
    }

    private val tourStep: Runnable = object : Runnable {
        override fun run() {
            if (!tourOn || !started) return
            val list = st.displayList()
            if (list.isEmpty()) { stopTour(); return }
            val pos = list.indexOf(current)
            showFull(list[(pos + 1) % list.size])
            handler.postDelayed(this, app.tourSec * 1000L)
        }
    }

    private fun stopTour() {
        if (!tourOn) return
        tourOn = false
        handler.removeCallbacks(tourStep)
    }

    private val clockTick: Runnable = object : Runnable {
        override fun run() {
            clock.text = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
            if (visible) handler.postDelayed(this, 1000)
        }
    }

    // ================================================================ remote keys

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (dimView?.visibility == View.VISIBLE) { undim(); return true }
        lastInputAt = System.currentTimeMillis()
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && dimView?.visibility == View.VISIBLE) {
            undim()
            return true
        }
        lastInputAt = System.currentTimeMillis()
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && current < 0 && visible) showLabels()
        // PTZ: hold an arrow to turn, release to stop
        if (ptzMode && current >= 0) {
            val dir = when (event.keyCode) {
                KeyEvent.KEYCODE_DPAD_LEFT -> intArrayOf(-50, 0, 0)
                KeyEvent.KEYCODE_DPAD_RIGHT -> intArrayOf(50, 0, 0)
                KeyEvent.KEYCODE_DPAD_UP -> intArrayOf(0, 50, 0)
                KeyEvent.KEYCODE_DPAD_DOWN -> intArrayOf(0, -50, 0)
                KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_PAGE_UP -> intArrayOf(0, 0, 50)
                KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_PAGE_DOWN -> intArrayOf(0, 0, -50)
                else -> null
            }
            if (dir != null) {
                if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) ptzSend(current, dir[0], dir[1], dir[2])
                if (event.action == KeyEvent.ACTION_UP) ptzSend(current, 0, 0, 0)
                return true
            }
        }
        if (event.action == KeyEvent.ACTION_DOWN && nightAuto) {
            // someone is watching: stay on this camera
            nightAuto = false
            handler.removeCallbacks(nightReturn)
        }
        if (tourOn && event.action == KeyEvent.ACTION_DOWN &&
            event.keyCode != KeyEvent.KEYCODE_VOLUME_UP && event.keyCode != KeyEvent.KEYCODE_VOLUME_DOWN &&
            event.keyCode != KeyEvent.KEYCODE_VOLUME_MUTE
        ) {
            stopTour()
            showBanner("Auto rotate stopped", 0xE63B9CFF.toInt(), 2500)
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (current >= 0) {
            if (zoomMode || zoom > 1f) {
                val sx = fullVideo.width * 0.08f
                val sy = fullVideo.height * 0.08f
                when (keyCode) {
                    KeyEvent.KEYCODE_DPAD_LEFT -> { pan(sx, 0f); return true }
                    KeyEvent.KEYCODE_DPAD_RIGHT -> { pan(-sx, 0f); return true }
                    KeyEvent.KEYCODE_DPAD_UP -> { pan(0f, sy); return true }
                    KeyEvent.KEYCODE_DPAD_DOWN -> { pan(0f, -sy); return true }
                }
            } else {
                val list = st.displayList()
                val pos = list.indexOf(current)
                if (list.isNotEmpty() && pos >= 0) {
                    when (keyCode) {
                        KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_NEXT -> {
                            showFull(list[(pos + 1) % list.size]); return true
                        }
                        KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                            showFull(list[(pos + list.size - 1) % list.size]); return true
                        }
                    }
                }
            }
            if (keyCode == KeyEvent.KEYCODE_MENU) { showFullMenu(); return true }
        } else if (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_SETTINGS) {
            if (menuPanel.visibility == View.VISIBLE) closePanel() else openPanel()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        when {
            menuPanel.visibility == View.VISIBLE -> closePanel()
            current >= 0 && ptzMode -> stopPtzMode()
            current >= 0 && (zoomMode || zoom > 1f) -> {
                resetZoom()
                fullHint.text = "◀ ▶ change camera   ·   hold OK = menu   ·   BACK = grid"
            }
            current >= 0 -> backToGrid()
            moveCam >= 0 -> cancelMove()
            else -> {
                // keep alerts, Telegram and online view running in the background
                toast("Home CCTV keeps running in the background (alerts + Telegram). ☰ Menu › Exit completely to stop it.")
                moveTaskToBack(true)
            }
        }
    }
}
