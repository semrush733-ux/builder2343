package com.bwpexperts.cctvtv

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.Toast

class SettingsActivity : Activity() {

    private lateinit var profiles: MutableList<NvrProfile>
    private var active = 0
    private var pendingChannels: MutableList<Int>? = null
    private val dlg = android.R.style.Theme_DeviceDefault_Dialog_Alert

    private lateinit var profileBtn: Button
    private lateinit var label: EditText
    private lateinit var ip: EditText
    private lateinit var rtspPort: EditText
    private lateinit var httpPort: EditText
    private lateinit var user: EditText
    private lateinit var pass: EditText
    private lateinit var names: EditText
    private lateinit var syncBtn: Button
    private lateinit var pin: EditText
    private lateinit var tourSec: EditText
    private lateinit var motionFocus: CheckBox
    private lateinit var offlineAlert: CheckBox
    private lateinit var autoStart: CheckBox
    private lateinit var nightStart: EditText
    private lateinit var nightEnd: EditText
    private lateinit var nightAlarm: CheckBox
    private lateinit var nightFull: CheckBox
    private lateinit var tgOn: CheckBox
    private lateinit var tgToken: EditText
    private lateinit var tgChat: EditText
    private lateinit var tgNightOnly: CheckBox

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_settings)
        profileBtn = findViewById(R.id.profileBtn)
        label = findViewById(R.id.label)
        ip = findViewById(R.id.ip)
        rtspPort = findViewById(R.id.rtspPort)
        httpPort = findViewById(R.id.httpPort)
        user = findViewById(R.id.user)
        pass = findViewById(R.id.pass)
        names = findViewById(R.id.names)
        syncBtn = findViewById(R.id.syncBtn)
        pin = findViewById(R.id.pin)
        tourSec = findViewById(R.id.tourSec)
        motionFocus = findViewById(R.id.motionFocus)
        offlineAlert = findViewById(R.id.offlineAlert)
        autoStart = findViewById(R.id.autoStart)
        nightStart = findViewById(R.id.nightStart)
        nightEnd = findViewById(R.id.nightEnd)
        nightAlarm = findViewById(R.id.nightAlarm)
        nightFull = findViewById(R.id.nightFull)
        tgOn = findViewById(R.id.tgOn)
        tgToken = findViewById(R.id.tgToken)
        tgChat = findViewById(R.id.tgChat)
        tgNightOnly = findViewById(R.id.tgNightOnly)

        profiles = Store.profiles(this)
        active = Store.activeIndex(this).coerceIn(0, profiles.size - 1)
        fill()

        val a = Store.app(this)
        pin.setText(a.pin)
        tourSec.setText(a.tourSec.toString())
        motionFocus.isChecked = a.motionFocus
        offlineAlert.isChecked = a.offlineAlert
        autoStart.isChecked = a.autoStart
        nightStart.setText(a.nightStart)
        nightEnd.setText(a.nightEnd)
        nightAlarm.isChecked = a.nightAlarm
        nightFull.isChecked = a.nightFull
        tgOn.isChecked = a.tgOn
        tgToken.setText(a.tgToken)
        tgChat.setText(a.tgChat)
        tgNightOnly.isChecked = a.tgNightOnly
        findViewById<Button>(R.id.tgFind).setOnClickListener { findChatId() }
        findViewById<Button>(R.id.tgTest).setOnClickListener { sendTest() }

        profileBtn.setOnClickListener { chooseProfile() }
        syncBtn.setOnClickListener { sync() }
        findViewById<Button>(R.id.save).setOnClickListener { save() }
        ip.requestFocus()
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()

    private fun fill() {
        val p = profiles[active]
        profileBtn.text = "NVR: ${p.label}  ▾   (switch / add NVR)"
        label.setText(p.label)
        ip.setText(p.ip)
        rtspPort.setText(p.rtspPort.toString())
        httpPort.setText(p.httpPort.toString())
        user.setText(p.user)
        pass.setText(p.pass)
        names.setText(p.names.joinToString("\n"))
        pendingChannels = null
    }

    /** Profile from the fields (no validation). */
    private fun collect(): NvrProfile {
        val old = profiles[active]
        val list = names.text.toString().split("\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableList()
        val p = NvrProfile(
            id = old.id,
            label = label.text.toString().trim().ifBlank { "NVR" },
            ip = ip.text.toString().trim(),
            rtspPort = rtspPort.text.toString().trim().toIntOrNull() ?: 554,
            httpPort = httpPort.text.toString().trim().toIntOrNull() ?: 80,
            user = user.text.toString().trim(),
            pass = pass.text.toString(),
            names = list,
            channels = (pendingChannels ?: old.channels).toMutableList()
        )
        p.normalize()
        return p
    }

    private fun chooseProfile() {
        val items = ArrayList<String>()
        profiles.forEach { items.add("${it.label} · ${it.ip.ifBlank { "(khali)" }}") }
        items.add("+ Add a new NVR")
        if (profiles.size > 1) items.add("− Delete this NVR (${profiles[active].label})")
        AlertDialog.Builder(this, dlg)
            .setTitle("NVR")
            .setItems(items.toTypedArray()) { _, w ->
                profiles[active] = collect()
                when {
                    w < profiles.size -> { active = w; fill() }
                    w == profiles.size -> {
                        profiles.add(NvrProfile.blank())
                        active = profiles.size - 1
                        fill()
                    }
                    else -> AlertDialog.Builder(this, dlg)
                        .setTitle("Delete ${profiles[active].label}?")
                        .setPositiveButton("Delete") { _, _ ->
                            profiles.removeAt(active)
                            active = 0
                            Store.saveProfiles(this, profiles)
                            Store.setActive(this, 0)
                            fill()
                        }
                        .setNegativeButton("Cancel", null)
                        .show()
                }
            }
            .show()
    }

    private fun sync() {
        val p = collect()
        if (p.ip.isBlank() || p.user.isBlank() || p.pass.isBlank()) {
            toast("Enter the IP, username and password first")
            return
        }
        syncBtn.isEnabled = false
        syncBtn.text = "Loading cameras from the NVR…"
        Thread {
            try {
                val ch = Isapi(p).channels()
                runOnUiThread {
                    if (ch.isEmpty()) toast("No IP cameras found on the NVR")
                    else {
                        names.setText(ch.joinToString("\n") { it.name })
                        pendingChannels = ch.map { it.id }.toMutableList()
                        toast("Found ${ch.size} cameras. Press Save.")
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { toast("Could not reach the NVR: ${e.message ?: "error"}. Check the IP and HTTP port.") }
            } finally {
                runOnUiThread {
                    syncBtn.isEnabled = true
                    syncBtn.text = "⟳  Load cameras and names from the NVR"
                }
            }
        }.start()
    }

    private fun findChatId() {
        val token = tgToken.text.toString().trim()
        if (token.isEmpty()) { toast("Enter the bot token first"); return }
        toast("Looking for your chat ID…")
        Thread {
            val r = try { Telegram.findChatId(token) ?: "" } catch (e: Exception) { "!" + (e.message ?: "error") }
            runOnUiThread {
                when {
                    r.startsWith("!") -> toast("Telegram error: ${r.drop(1)}")
                    r.isEmpty() -> toast("No message found. Send any message to your bot in Telegram, then try again.")
                    else -> { tgChat.setText(r); toast("Chat ID found: $r") }
                }
            }
        }.start()
    }

    private fun sendTest() {
        val token = tgToken.text.toString().trim()
        val chat = tgChat.text.toString().trim()
        if (token.isEmpty() || chat.isEmpty()) { toast("Enter the bot token and chat ID first"); return }
        Thread {
            val err = try {
                Telegram.sendMessage(token, chat, "✅ Home CCTV is connected. Camera alerts will arrive here.")
                null
            } catch (e: Exception) { e.message ?: "error" }
            runOnUiThread { toast(if (err == null) "Test message sent. Check Telegram." else "Telegram error: $err") }
        }.start()
    }

    private fun save() {
        val p = collect()
        if (!p.isSet) {
            toast("IP, username, password and at least one camera are required")
            return
        }
        val pinText = pin.text.toString().trim()
        if (pinText.isNotEmpty() && pinText.length < 4) {
            toast("PIN must be at least 4 digits (or leave it empty)")
            return
        }
        val ns = nightStart.text.toString().trim()
        val ne = nightEnd.text.toString().trim()
        val oldApp = Store.app(this)
        if (!oldApp.validTime(ns) || !oldApp.validTime(ne)) {
            toast("Night hours must look like 23:00 and 06:00")
            return
        }
        if (tgOn.isChecked && (tgToken.text.isBlank() || tgChat.text.isBlank())) {
            toast("For Telegram alerts, enter the bot token and chat ID (or untick Telegram)")
            return
        }
        profiles[active] = p
        Store.saveProfiles(this, profiles)
        Store.setActive(this, active)
        Store.saveApp(
            this, oldApp.copy(
                pin = pinText,
                tourSec = tourSec.text.toString().trim().toIntOrNull() ?: 15,
                motionFocus = motionFocus.isChecked,
                offlineAlert = offlineAlert.isChecked,
                autoStart = autoStart.isChecked,
                nightStart = ns,
                nightEnd = ne,
                nightAlarm = nightAlarm.isChecked,
                nightFull = nightFull.isChecked,
                tgOn = tgOn.isChecked,
                tgToken = tgToken.text.toString().trim(),
                tgChat = tgChat.text.toString().trim(),
                tgNightOnly = tgNightOnly.isChecked
            )
        )
        toast("Saved")
        finish()
    }
}
