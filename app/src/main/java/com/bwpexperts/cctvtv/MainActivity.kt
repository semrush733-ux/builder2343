package com.bwpexperts.cctvtv

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.TextView
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.util.VLCVideoLayout
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : Activity() {

    private var libVlc: LibVLC? = null
    private val gridPlayers = ArrayList<MediaPlayer>()
    private val tileVideos = ArrayList<VLCVideoLayout>()
    private val tiles = ArrayList<View>()

    private lateinit var cfg: Config
    private lateinit var gridView: GridLayout
    private lateinit var fullView: FrameLayout
    private lateinit var fullVideo: VLCVideoLayout
    private lateinit var fullTitle: TextView
    private lateinit var clock: TextView
    private lateinit var nvrLabel: TextView

    private var fullPlayer: MediaPlayer? = null
    private var current = -1
    private var lastFocus = 0
    private val handler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(R.layout.activity_main)
        gridView = findViewById(R.id.grid)
        fullView = findViewById(R.id.full)
        fullVideo = findViewById(R.id.fullVideo)
        fullTitle = findViewById(R.id.fullTitle)
        clock = findViewById(R.id.clock)
        nvrLabel = findViewById(R.id.nvr)
        fullView.setOnClickListener { backToGrid() }
    }

    override fun onStart() {
        super.onStart()
        cfg = Config.load(this)
        if (!cfg.isSet) {
            startActivity(Intent(this, SettingsActivity::class.java))
            return
        }
        nvrLabel.text = "NVR ${cfg.ip}"
        libVlc = LibVLC(this, arrayListOf("--rtsp-tcp", "--network-caching=400"))
        buildGrid()
        if (current in cfg.names.indices) showFull(current) else {
            current = -1
            startGrid()
        }
        tickClock()
    }

    override fun onStop() {
        super.onStop()
        handler.removeCallbacksAndMessages(null)
        stopGrid()
        stopFull()
        libVlc?.release()
        libVlc = null
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun buildGrid() {
        gridView.removeAllViews()
        tiles.clear()
        tileVideos.clear()
        val n = cfg.names.size
        val total = n + 1 // + settings tile
        val cols = when {
            total <= 4 -> 2
            total <= 12 -> 4
            else -> 5
        }
        val rows = (total + cols - 1) / cols
        gridView.columnCount = cols
        gridView.rowCount = rows

        for (i in 0 until total) {
            val isCam = i < n
            val tile = layoutInflater.inflate(
                if (isCam) R.layout.tile_camera else R.layout.tile_settings, gridView, false
            )
            val lp = GridLayout.LayoutParams(
                GridLayout.spec(i / cols, 1f),
                GridLayout.spec(i % cols, 1f)
            )
            lp.width = 0
            lp.height = 0
            val m = dp(4)
            lp.setMargins(m, m, m, m)
            tile.layoutParams = lp

            if (isCam) {
                tile.findViewById<TextView>(R.id.ch).text = "D${i + 1}"
                tile.findViewById<TextView>(R.id.name).text = cfg.names[i]
                tileVideos.add(tile.findViewById(R.id.video))
                tile.setOnClickListener { showFull(i) }
            } else {
                tile.setOnClickListener {
                    startActivity(Intent(this, SettingsActivity::class.java))
                }
            }
            val idx = i
            tile.setOnFocusChangeListener { _, has -> if (has && idx < n) lastFocus = idx }
            gridView.addView(tile)
            tiles.add(tile)
        }
    }

    private fun play(mp: MediaPlayer, url: String, audio: Boolean) {
        val vlc = libVlc ?: return
        val media = Media(vlc, Uri.parse(url))
        media.setHWDecoderEnabled(true, false)
        media.addOption(":network-caching=400")
        media.addOption(":rtsp-tcp")
        if (!audio) media.addOption(":no-audio")
        mp.media = media
        media.release()
        mp.play()
    }

    private fun startGrid() {
        val vlc = libVlc ?: return
        fullView.visibility = View.GONE
        gridView.visibility = View.VISIBLE
        stopGrid()
        tileVideos.forEachIndexed { i, layout ->
            val mp = MediaPlayer(vlc)
            mp.attachViews(layout, null, false, false)
            play(mp, cfg.url(i, sub = true), audio = false)
            gridPlayers.add(mp)
        }
        tiles.getOrNull(lastFocus)?.requestFocus()
    }

    private fun stopGrid() {
        for (mp in gridPlayers) {
            mp.stop()
            mp.detachViews()
            mp.release()
        }
        gridPlayers.clear()
    }

    private fun showFull(i: Int) {
        val vlc = libVlc ?: return
        current = i
        lastFocus = i
        stopGrid()
        stopFull()
        gridView.visibility = View.GONE
        fullView.visibility = View.VISIBLE
        fullTitle.text = "D${i + 1}  ·  ${cfg.names[i]}"
        val mp = MediaPlayer(vlc)
        mp.attachViews(fullVideo, null, false, false)
        play(mp, cfg.url(i, sub = false), audio = true)
        fullPlayer = mp
        fullView.requestFocus()
    }

    private fun stopFull() {
        fullPlayer?.let {
            it.stop()
            it.detachViews()
            it.release()
        }
        fullPlayer = null
    }

    private fun backToGrid() {
        current = -1
        stopFull()
        startGrid()
    }

    private fun tickClock() {
        clock.text = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        handler.postDelayed({ tickClock() }, 1000)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (current >= 0) {
            val n = cfg.names.size
            when (keyCode) {
                KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_NEXT -> {
                    showFull((current + 1) % n); return true
                }
                KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                    showFull((current + n - 1) % n); return true
                }
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                    backToGrid(); return true
                }
            }
        }
        if (keyCode == KeyEvent.KEYCODE_MENU) {
            startActivity(Intent(this, SettingsActivity::class.java))
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (current >= 0) backToGrid() else super.onBackPressed()
    }
}
