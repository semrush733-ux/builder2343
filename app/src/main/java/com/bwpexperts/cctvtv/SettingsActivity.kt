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

        profiles = Store.profiles(this)
        active = Store.activeIndex(this).coerceIn(0, profiles.size - 1)
        fill()

        val a = Store.app(this)
        pin.setText(a.pin)
        tourSec.setText(a.tourSec.toString())
        motionFocus.isChecked = a.motionFocus
        offlineAlert.isChecked = a.offlineAlert
        autoStart.isChecked = a.autoStart

        profileBtn.setOnClickListener { chooseProfile() }
        syncBtn.setOnClickListener { sync() }
        findViewById<Button>(R.id.save).setOnClickListener { save() }
        ip.requestFocus()
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()

    private fun fill() {
        val p = profiles[active]
        profileBtn.text = "NVR: ${p.label}  ▾   (badlein / naya NVR)"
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
        items.add("+ Naya NVR add karein")
        if (profiles.size > 1) items.add("− Yeh NVR delete karein (${profiles[active].label})")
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
                        .setTitle("${profiles[active].label} delete karein?")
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
            toast("Pehle IP, username aur password likhein")
            return
        }
        syncBtn.isEnabled = false
        syncBtn.text = "NVR se cameras la raha hoon…"
        Thread {
            try {
                val ch = Isapi(p).channels()
                runOnUiThread {
                    if (ch.isEmpty()) toast("NVR mein koi IP camera nahi mila")
                    else {
                        names.setText(ch.joinToString("\n") { it.name })
                        pendingChannels = ch.map { it.id }.toMutableList()
                        toast("${ch.size} cameras mile. Save dabayen.")
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { toast("NVR se rabta nahi hua: ${e.message ?: "error"}. IP aur HTTP port check karein.") }
            } finally {
                runOnUiThread {
                    syncBtn.isEnabled = true
                    syncBtn.text = "⟳  NVR se cameras aur naam lao"
                }
            }
        }.start()
    }

    private fun save() {
        val p = collect()
        if (!p.isSet) {
            toast("IP, username, password aur kam az kam 1 camera zaroori hai")
            return
        }
        val pinText = pin.text.toString().trim()
        if (pinText.isNotEmpty() && pinText.length < 4) {
            toast("PIN kam az kam 4 number ka ho (ya khali chhor dein)")
            return
        }
        profiles[active] = p
        Store.saveProfiles(this, profiles)
        Store.setActive(this, active)
        val oldApp = Store.app(this)
        Store.saveApp(
            this, AppSettings(
                hdGrid = oldApp.hdGrid,
                enhance = oldApp.enhance,
                bigHd = oldApp.bigHd,
                pin = pinText,
                tourSec = tourSec.text.toString().trim().toIntOrNull() ?: 15,
                motionFocus = motionFocus.isChecked,
                offlineAlert = offlineAlert.isChecked,
                autoStart = autoStart.isChecked
            )
        )
        toast("Saved")
        finish()
    }
}
