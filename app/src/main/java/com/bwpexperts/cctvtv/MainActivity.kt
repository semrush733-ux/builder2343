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
import android.view.DragEvent
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.TextView
import android.widget.Toast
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

    /** One entry per camera tile currently on screen. */
    private class Tile(val cam: Int, val view: View, val video: VLCVideoLayout, val sub: Boolean)
    private val camTiles = ArrayList<Tile>()
    private var settingsTile: View? = null

    private lateinit var cfg: Config
    private lateinit var st: ViewState
    private lateinit var gridView: GridLayout
    private lateinit var fullView: FrameLayout
    private lateinit var fullVideo: VLCVideoLayout
    private lateinit var fullTitle: TextView
    private lateinit var clock: TextView
    private lateinit var nvrLabel: TextView
    private lateinit var modeLabel: TextView

    private var fullPlayer: MediaPlayer? = null
    private var current = -1          // camera shown full screen, -1 = grid
    private var lastFocusCam = -1
    private var moveCam = -1          // camera picked up with the remote (move mode)
    private var dragCam = -1          // camera being dragged by touch / mouse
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
        modeLabel = findViewById(R.id.modeLabel)
        fullView.setOnClickListener { backToGrid() }
    }

    override fun onStart() {
        super.onStart()
        cfg = Config.load(this)
        if (!cfg.isSet) {
            startActivity(Intent(this, SettingsActivity::class.java))
            return
        }
        st = ViewState.load(this, cfg.names.size)
        nvrLabel.text = "NVR ${cfg.ip}"
        libVlc = LibVLC(this, arrayListOf("--rtsp-tcp", "--network-caching=400"))
        moveCam = -1
        if (current in st.visible()) showFull(current) else {
            current = -1
            rebuild()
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

    // ---------------------------------------------------------------- layout

    private fun rebuild() {
        stopGrid()
        buildGrid()
        startGrid()
        updateModeLabel()
    }

    private fun updateModeLabel() {
        val hiddenCount = st.hidden.size
        val parts = ArrayList<String>()
        parts.add(if (st.focus) "Bari screen layout" else "Grid layout")
        if (hiddenCount > 0) parts.add("$hiddenCount hidden")
        if (moveCam >= 0) parts.add("MOVE: ${cfg.names[moveCam]} → jagah chun kar OK")
        modeLabel.text = parts.joinToString("  ·  ")
        modeLabel.setTextColor(if (moveCam >= 0) 0xFFF59E0B.toInt() else 0xFF9AA6B5.toInt())
    }

    private fun lp(row: Int, rowSpan: Int, col: Int, colSpan: Int): GridLayout.LayoutParams {
        val p = GridLayout.LayoutParams(
            GridLayout.spec(row, rowSpan, 1f),
            GridLayout.spec(col, colSpan, 1f)
        )
        p.width = 0
        p.height = 0
        val m = dp(4)
        p.setMargins(m, m, m, m)
        return p
    }

    private fun buildGrid() {
        gridView.removeAllViews()
        camTiles.clear()
        settingsTile = null
        val list = st.displayList()

        if (st.focus && list.size >= 2) {
            // one big camera + small ones in the right column and bottom row
            val others = list.drop(1)
            val slotsNeeded = others.size + 1 // + settings tile
            var k = 3
            while (2 * k - 1 < slotsNeeded) k++
            gridView.columnCount = k
            gridView.rowCount = k
            addCamTile(list[0], lp(0, k - 1, 0, k - 1), big = true)
            val slots = ArrayList<Pair<Int, Int>>()
            for (r in 0 until k - 1) slots.add(r to k - 1)
            for (c in 0 until k) slots.add(k - 1 to c)
            var s = 0
            for (cam in others) {
                val (r, c) = slots[s++]
                addCamTile(cam, lp(r, 1, c, 1), big = false)
            }
            val (r, c) = slots[s++]
            addSettingsTile(lp(r, 1, c, 1))
            while (s < slots.size) {
                val (er, ec) = slots[s++]
                gridView.addView(View(this).apply { layoutParams = lp(er, 1, ec, 1) })
            }
        } else {
            val total = list.size + 1
            val cols = when {
                total <= 2 -> total
                total <= 4 -> 2
                total <= 9 -> if (total <= 6) 3 else 4
                total <= 12 -> 4
                else -> 5
            }.coerceAtLeast(1)
            val rows = (total + cols - 1) / cols
            gridView.columnCount = cols
            gridView.rowCount = rows
            list.forEachIndexed { i, cam -> addCamTile(cam, lp(i / cols, 1, i % cols, 1), big = false) }
            val i = list.size
            addSettingsTile(lp(i / cols, 1, i % cols, 1))
            for (e in total until rows * cols) {
                gridView.addView(View(this).apply { layoutParams = lp(e / cols, 1, e % cols, 1) })
            }
        }

        // restore focus
        val target = camTiles.firstOrNull { it.cam == (if (moveCam >= 0) moveCam else lastFocusCam) }
        (target?.view ?: camTiles.firstOrNull()?.view ?: settingsTile)?.requestFocus()
    }

    private fun addCamTile(cam: Int, params: GridLayout.LayoutParams, big: Boolean) {
        val tile = layoutInflater.inflate(R.layout.tile_camera, gridView, false)
        tile.layoutParams = params
        tile.findViewById<TextView>(R.id.ch).text = "D${cam + 1}"
        tile.findViewById<TextView>(R.id.name).text = cfg.names[cam]
        tile.findViewById<View>(R.id.mainBadge).visibility = if (big) View.VISIBLE else View.GONE
        tile.findViewById<View>(R.id.moveMark).visibility = if (cam == moveCam) View.VISIBLE else View.GONE

        tile.setOnClickListener { onTileClick(cam) }
        tile.setOnLongClickListener { v ->
            if (v.isInTouchMode) startDrag(v, cam) else showCamMenu(cam)
            true
        }
        tile.setOnKeyListener { _, keyCode, event ->
            if (keyCode == KeyEvent.KEYCODE_MENU && event.action == KeyEvent.ACTION_UP) {
                showCamMenu(cam); true
            } else false
        }
        tile.setOnFocusChangeListener { _, has -> if (has) lastFocusCam = cam }
        tile.setOnDragListener { v, e -> onTileDrag(v, e, cam) }

        gridView.addView(tile)
        // big tile uses the HD main stream, small tiles the light sub stream
        camTiles.add(Tile(cam, tile, tile.findViewById(R.id.video), sub = !big))
    }

    private fun addSettingsTile(params: GridLayout.LayoutParams) {
        val tile = layoutInflater.inflate(R.layout.tile_settings, gridView, false)
        tile.layoutParams = params
        tile.setOnClickListener {
            if (moveCam >= 0) cancelMove() else showMainMenu()
        }
        gridView.addView(tile)
        settingsTile = tile
    }

    // ---------------------------------------------------------------- actions

    private fun onTileClick(cam: Int) {
        if (moveCam >= 0) {
            // drop the picked-up camera here
            st.swap(moveCam, cam)
            st.save(this)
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
        camTiles.forEach {
            it.view.findViewById<View>(R.id.moveMark).visibility =
                if (it.cam == cam) View.VISIBLE else View.GONE
        }
        updateModeLabel()
        Toast.makeText(this, "Arrow se nayi jagah par jayein aur OK dabayen. BACK = cancel", Toast.LENGTH_LONG).show()
    }

    private fun cancelMove() {
        moveCam = -1
        camTiles.forEach { it.view.findViewById<View>(R.id.moveMark).visibility = View.GONE }
        updateModeLabel()
    }

    private fun makeMain(cam: Int) {
        st.main = cam
        st.focus = true
        st.save(this)
        lastFocusCam = cam
        rebuild()
    }

    private fun hideCam(cam: Int) {
        st.hide(cam)
        st.save(this)
        if (lastFocusCam == cam) lastFocusCam = -1
        rebuild()
        Toast.makeText(this, "${cfg.names[cam]} hide ho gaya. Wapas lane ke liye Settings tile.", Toast.LENGTH_LONG).show()
    }

    private fun showCamMenu(cam: Int) {
        val isBig = st.focus && st.mainOrFirst() == cam && st.visible().size >= 2
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add("Full screen dekhein" to { showFull(cam) })
        if (!isBig) items.add("Bari screen par lagayen" to { makeMain(cam) })
        items.add("Jagah badlein (move)" to { startMove(cam) })
        items.add("Hide karein" to { hideCam(cam) })
        if (st.focus) items.add("Sab barabar (grid layout)" to { st.focus = false; st.save(this); rebuild() })
        AlertDialog.Builder(this)
            .setTitle("D${cam + 1} · ${cfg.names[cam]}")
            .setItems(items.map { it.first }.toTypedArray()) { _, w -> items[w].second() }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showMainMenu() {
        val items = ArrayList<Pair<String, () -> Unit>>()
        items.add((if (st.focus) "Layout: sab barabar (grid)" else "Layout: ek bari screen") to {
            st.focus = !st.focus
            st.save(this)
            rebuild()
        })
        if (st.hidden.isNotEmpty()) items.add("Hidden cameras wapas lao (${st.hidden.size})" to { showUnhideDialog() })
        items.add("NVR settings" to { startActivity(Intent(this, SettingsActivity::class.java)) })
        AlertDialog.Builder(this)
            .setTitle("Home CCTV")
            .setItems(items.map { it.first }.toTypedArray()) { _, w -> items[w].second() }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showUnhideDialog() {
        val all = cfg.names.indices.toList()
        val labels = all.map { "D${it + 1} · ${cfg.names[it]}" }.toTypedArray()
        val checked = all.map { it !in st.hidden }.toBooleanArray()
        AlertDialog.Builder(this)
            .setTitle("Kaunse cameras dikhane hain?")
            .setMultiChoiceItems(labels, checked) { _, w, isChecked -> checked[w] = isChecked }
            .setPositiveButton("Save") { _, _ ->
                st.hidden.clear()
                all.forEach { if (!checked[it]) st.hidden.add(it) }
                st.save(this)
                rebuild()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    // ---------------------------------------------------------------- touch drag & drop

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
                st.save(this)
                lastFocusCam = from
                handler.post { rebuild() }
                return true
            }
            DragEvent.ACTION_DRAG_ENDED -> {
                v.isActivated = false
                v.alpha = 1f
                if (cam == dragCam) {
                    dragCam = -1
                    // long press without moving anywhere = open the options menu
                    if (!e.result) handler.post { showCamMenu(cam) }
                }
                return true
            }
        }
        return true
    }

    // ---------------------------------------------------------------- playback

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
        for (t in camTiles) {
            val mp = MediaPlayer(vlc)
            mp.attachViews(t.video, null, false, false)
            play(mp, cfg.url(t.cam, sub = t.sub), audio = false)
            gridPlayers.add(mp)
        }
    }

    private fun stopGrid() {
        for (mp in gridPlayers) {
            mp.stop()
            mp.detachViews()
            mp.release()
        }
        gridPlayers.clear()
    }

    private fun showFull(cam: Int) {
        val vlc = libVlc ?: return
        current = cam
        lastFocusCam = cam
        stopGrid()
        stopFull()
        gridView.visibility = View.GONE
        fullView.visibility = View.VISIBLE
        fullTitle.text = "D${cam + 1}  ·  ${cfg.names[cam]}"
        val mp = MediaPlayer(vlc)
        mp.attachViews(fullVideo, null, false, false)
        play(mp, cfg.url(cam, sub = false), audio = true)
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
        rebuild()
    }

    private fun tickClock() {
        clock.text = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        handler.postDelayed({ tickClock() }, 1000)
    }

    // ---------------------------------------------------------------- remote keys

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (current >= 0) {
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
            if (keyCode == KeyEvent.KEYCODE_DPAD_CENTER || keyCode == KeyEvent.KEYCODE_ENTER) {
                backToGrid(); return true
            }
        } else if (keyCode == KeyEvent.KEYCODE_MENU && currentFocus == settingsTile) {
            showMainMenu(); return true
        }
        return super.onKeyDown(keyCode, event)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        when {
            current >= 0 -> backToGrid()
            moveCam >= 0 -> cancelMove()
            else -> super.onBackPressed()
        }
    }
}
