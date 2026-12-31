package com.bwpexperts.cctvalarm

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.InputType
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Pairing with the TV, status, test and settings. */
class MainActivity : Activity() {

    private lateinit var status: TextView
    private lateinit var codeEt: EditText
    private lateinit var serverEt: EditText
    private lateinit var history: TextView
    private lateinit var fixes: LinearLayout
    private val h = Handler(Looper.getMainLooper())
    private val tick = object : Runnable {
        override fun run() { refresh(); h.postDelayed(this, 2000) }
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Alarm.channels(this)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(18), dp(18), dp(18), dp(24)) }
        fun title(t: String, size: Float = 16f) = TextView(this).apply {
            text = t; textSize = size; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); setPadding(0, dp(16), 0, dp(6))
        }
        fun note(t: String) = TextView(this).apply { text = t; textSize = 13f; setTextColor(Color.rgb(154, 166, 181)) }
        fun input(hint: String) = EditText(this).apply {
            this.hint = hint; setSingleLine(); setTextColor(Color.WHITE); setHintTextColor(Color.rgb(100, 110, 125))
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        }
        fun button(t: String, color: Int = Color.rgb(59, 156, 255), click: () -> Unit) = Button(this).apply {
            text = t; setTextColor(Color.WHITE); setBackgroundColor(color); isAllCaps = false; textSize = 16f
            setOnClickListener { click() }
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(10) }
        }

        root.addView(title("🚨 CCTV Alarm", 26f))
        status = TextView(this).apply { textSize = 16f; setPadding(0, dp(4), 0, dp(4)) }
        root.addView(status)
        fixes = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        root.addView(fixes)

        root.addView(title("Pair with the TV"))
        root.addView(note("On the TV: ☰ Menu › Radar zones & siren › 📱 Phone alarm. Scan the QR code with this phone's camera, or type the code shown there."))
        codeEt = input("Pairing code, e.g. k7m2-p9xq-4tzb").apply { setText(pretty(Prefs.code(this@MainActivity))) }
        root.addView(codeEt)
        serverEt = input("Server (leave as it is)").apply { setText(Prefs.server(this@MainActivity)) }
        root.addView(serverEt)
        root.addView(button("Save") { save(codeEt.text.toString(), serverEt.text.toString()) })

        root.addView(title("Alarm"))
        val secBtn = button("Rings for ${Prefs.seconds(this)} seconds (change)", Color.rgb(42, 54, 72)) {}
        secBtn.setOnClickListener {
            val next = when (Prefs.seconds(this)) { 30 -> 60; 60 -> 120; 120 -> 300; else -> 30 }
            Prefs.setSeconds(this, next)
            secBtn.text = "Rings for $next seconds (change)"
        }
        root.addView(secBtn)
        root.addView(button("Test alarm (rings now)", Color.rgb(220, 38, 38)) { Alarm.start(this, "Test alarm from the phone") })
        root.addView(button("Stop alarm", Color.rgb(42, 54, 72)) { Alarm.stop() })

        root.addView(title("Last alarms"))
        history = TextView(this).apply { textSize = 14f; setTextColor(Color.rgb(220, 226, 235)) }
        root.addView(history)

        setContentView(ScrollView(this).apply { addView(root) })

        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        handlePairLink(intent)
        ListenService.start(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handlePairLink(intent)
    }

    /** hcctvalarm://pair?code=xxxx&server=https://ntfy.sh from the TV's QR code */
    private fun handlePairLink(i: Intent?) {
        val u = i?.data ?: return
        if (u.scheme != "hcctvalarm") return
        val code = u.getQueryParameter("code") ?: return
        val server = u.getQueryParameter("server") ?: Prefs.server(this)
        codeEt.setText(pretty(Prefs.normalize(code)))
        serverEt.setText(server)
        save(code, server)
    }

    private fun pretty(c: String) = c.chunked(4).joinToString("-")

    private fun save(code: String, server: String) {
        val c = Prefs.normalize(code)
        if (c.length < 8) { Toast.makeText(this, "Type the full code from the TV", Toast.LENGTH_LONG).show(); return }
        Prefs.save(this, c, server.ifBlank { "https://ntfy.sh" })
        Prefs.setLastId(this, "")
        ListenService.restart(this)
        Toast.makeText(this, "Paired. The phone will ring when the TV radar sees a person.", Toast.LENGTH_LONG).show()
    }

    override fun onResume() {
        super.onResume()
        h.post(tick)
    }

    override fun onPause() {
        h.removeCallbacks(tick)
        super.onPause()
    }

    private fun refresh() {
        val code = Prefs.code(this)
        status.text = when {
            code.isBlank() -> "⚪ Not paired yet"
            ListenService.connected -> "🟢 Connected · waiting for alarms"
            else -> "🟠 Connecting… " + ListenService.lastError
        }
        status.setTextColor(Color.WHITE)
        val f = SimpleDateFormat("dd MMM  hh:mm a", Locale.US)
        val hist = Prefs.history(this)
        history.text = if (hist.isEmpty()) "No alarms yet." else hist.joinToString("\n\n") { "${f.format(Date(it.first))}\n${it.second}" }

        // things that stop the alarm from working, with a button to fix each
        fixes.removeAllViews()
        fun fix(t: String, go: () -> Unit) = fixes.addView(Button(this).apply {
            text = "⚠ $t"; isAllCaps = false; setTextColor(Color.BLACK); setBackgroundColor(Color.rgb(250, 204, 21))
            setOnClickListener { try { go() } catch (_: Exception) {} }
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) }
        })
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            fix("Allow notifications") { requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1) }
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        if (Build.VERSION.SDK_INT >= 23 && !pm.isIgnoringBatteryOptimizations(packageName))
            fix("Battery: let CCTV Alarm run in the background") {
                @Suppress("BatteryLife")
                startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
            }
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 34 && !nm.canUseFullScreenIntent())
            fix("Allow the red alarm screen over the lock screen") {
                startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")))
            }
        fixes.visibility = if (fixes.childCount > 0) View.VISIBLE else View.GONE
    }
}
