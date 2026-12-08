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
    private var pendingIps: MutableList<String>? = null
    private lateinit var camPass: EditText
    private lateinit var summaryOn: CheckBox
    private lateinit var summaryTime: EditText
    private lateinit var dimNight: CheckBox
    private lateinit var pipOnLeave: CheckBox
    private lateinit var alertClip: CheckBox
    private lateinit var weeklyOn: CheckBox
    private lateinit var schedTimes: EditText
    private lateinit var schedCams: EditText
    private lateinit var webSite: EditText
    private lateinit var webKey: EditText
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
    private lateinit var tgRelay: EditText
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
        tgRelay = findViewById(R.id.tgRelay)
        tgNightOnly = findViewById(R.id.tgNightOnly)
        camPass = findViewById(R.id.camPass)
        summaryOn = findViewById(R.id.summaryOn)
        summaryTime = findViewById(R.id.summaryTime)
        dimNight = findViewById(R.id.dimNight)
        pipOnLeave = findViewById(R.id.pipOnLeave)
        alertClip = findViewById(R.id.alertClip)
        weeklyOn = findViewById(R.id.weeklyOn)
        schedTimes = findViewById(R.id.schedTimes)
        schedCams = findViewById(R.id.schedCams)
        webSite = findViewById(R.id.webSite)
        webKey = findViewById(R.id.webKey)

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
        tgRelay.setText(a.tgRelay)
        tgNightOnly.isChecked = a.tgNightOnly
        summaryOn.isChecked = a.summaryOn
        summaryTime.setText(a.summaryTime)
        dimNight.isChecked = a.dimNight
        pipOnLeave.isChecked = a.pipOnLeave
        alertClip.isChecked = a.alertClip
        weeklyOn.isChecked = a.weeklyOn
        schedTimes.setText(a.schedTimes)
        schedCams.setText(a.schedCams)
        webSite.setText(a.webSite)
        webKey.setText(a.webKey)
        findViewById<Button>(R.id.backupExport).setOnClickListener { exportBackup() }
        findViewById<Button>(R.id.backupImport).setOnClickListener { importBackup() }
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
        camPass.setText(p.camPass)
        pendingChannels = null
        pendingIps = null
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
            channels = (pendingChannels ?: old.channels).toMutableList(),
            camIps = (pendingIps ?: old.camIps).toMutableList(),
            camPass = camPass.text.toString()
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
                        pendingIps = ch.map { it.ip }.toMutableList()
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

    private fun exportBackup() {
        try {
            val f = Backup.saveFile(this)
            AlertDialog.Builder(this, dlg)
                .setTitle("Backup saved")
                .setMessage("Saved as ${f.name} (also in Downloads on Android 10+).")
                .setPositiveButton("Share / send") { _, _ ->
                    try {
                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.files", f)
                        startActivity(android.content.Intent.createChooser(
                            android.content.Intent(android.content.Intent.ACTION_SEND).setType("application/json")
                                .putExtra(android.content.Intent.EXTRA_STREAM, uri)
                                .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION), "Send backup"))
                    } catch (_: Exception) {
                        toast("No sharing app on this device. Use /backup in Telegram instead.")
                    }
                }
                .setNegativeButton("OK", null)
                .show()
        } catch (e: Exception) {
            toast("Backup failed: ${e.message}")
        }
    }

    private fun importBackup() {
        val pick = android.content.Intent(android.content.Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(android.content.Intent.CATEGORY_OPENABLE).setType("*/*")
        try {
            startActivityForResult(pick, 42)
        } catch (_: Exception) {
            // TVs often have no file picker: use the newest backup this app saved
            val f = Backup.latestLocal(this)
            if (f == null) toast("No file picker on this TV. Send the backup file to your Telegram bot to restore.")
            else confirmRestore(f.readText(), f.name)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 42 || resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        val text = try { contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) } } catch (_: Exception) { null }
        if (text == null) toast("Could not read that file") else confirmRestore(text, uri.lastPathSegment ?: "backup")
    }

    private fun confirmRestore(text: String, name: String) {
        AlertDialog.Builder(this, dlg)
            .setTitle("Restore $name?")
            .setMessage("All current settings will be replaced.")
            .setPositiveButton("Restore") { _, _ ->
                if (Backup.restore(this, text)) {
                    toast("Settings restored")
                    finish()
                } else toast("That file is not a Home CCTV backup")
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun findChatId() {
        val token = tgToken.text.toString().trim()
        if (token.isEmpty()) { toast("Enter the bot token first"); return }
        Telegram.base = Telegram.normalize(tgRelay.text.toString())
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
        Telegram.base = Telegram.normalize(tgRelay.text.toString())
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
        val badSched = schedTimes.text.toString().split(',', ';', ' ').map { it.trim() }.filter { it.isNotEmpty() }
            .firstOrNull { !Store.app(this).validTime(it) }
        if (badSched != null) {
            toast("Scheduled photo time \"$badSched\" must look like 07:00")
            return
        }
        val sumT = summaryTime.text.toString().trim()
        if (!oldApp.validTime(sumT)) {
            toast("Summary time must look like 08:00")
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
                tgRelay = tgRelay.text.toString().trim(),
                tgNightOnly = tgNightOnly.isChecked,
                summaryOn = summaryOn.isChecked,
                summaryTime = sumT,
                dimNight = dimNight.isChecked,
                pipOnLeave = pipOnLeave.isChecked,
                alertClip = alertClip.isChecked,
                weeklyOn = weeklyOn.isChecked,
                schedTimes = schedTimes.text.toString().trim(),
                schedCams = schedCams.text.toString().trim().ifBlank { "all" },
                webSite = webSite.text.toString().trim(),
                webKey = webKey.text.toString().trim()
            )
        )
        toast("Saved")
        finish()
    }
}
