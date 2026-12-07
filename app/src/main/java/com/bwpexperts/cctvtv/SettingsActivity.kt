package com.bwpexperts.cctvtv

import android.app.Activity
import android.os.Bundle
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.Toast

class SettingsActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_settings)

        val ip = findViewById<EditText>(R.id.ip)
        val port = findViewById<EditText>(R.id.port)
        val user = findViewById<EditText>(R.id.user)
        val pass = findViewById<EditText>(R.id.pass)
        val names = findViewById<EditText>(R.id.names)
        val auto = findViewById<CheckBox>(R.id.autoStart)

        val cfg = Config.load(this)
        ip.setText(cfg.ip)
        port.setText(cfg.port.toString())
        user.setText(cfg.user)
        pass.setText(cfg.pass)
        names.setText(cfg.names.joinToString("\n"))
        auto.isChecked = cfg.autoStart

        findViewById<Button>(R.id.save).setOnClickListener {
            val list = names.text.toString().split("\n").map { it.trim() }.filter { it.isNotEmpty() }
            val newCfg = Config(
                ip = ip.text.toString().trim(),
                port = port.text.toString().trim().toIntOrNull() ?: 554,
                user = user.text.toString().trim(),
                pass = pass.text.toString(),
                names = list,
                autoStart = auto.isChecked
            )
            if (!newCfg.isSet) {
                Toast.makeText(this, "IP, username, password aur kam az kam 1 camera zaroori hai", Toast.LENGTH_LONG).show()
                return@setOnClickListener
            }
            Config.save(this, newCfg)
            Toast.makeText(this, "Saved", Toast.LENGTH_SHORT).show()
            finish()
        }
        ip.requestFocus()
    }
}
