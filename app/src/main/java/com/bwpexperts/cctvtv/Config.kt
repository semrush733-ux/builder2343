package com.bwpexperts.cctvtv

import android.content.Context
import android.net.Uri

data class Config(
    val ip: String,
    val port: Int,
    val user: String,
    val pass: String,
    val names: List<String>,
    val autoStart: Boolean
) {
    val isSet: Boolean get() = ip.isNotBlank() && user.isNotBlank() && pass.isNotBlank() && names.isNotEmpty()

    /** Hikvision RTSP: channel N main = N01, sub = N02 */
    fun url(index: Int, sub: Boolean): String {
        val channelId = (index + 1) * 100 + if (sub) 2 else 1
        val u = Uri.encode(user)
        val p = Uri.encode(pass)
        return "rtsp://$u:$p@$ip:$port/Streaming/Channels/$channelId"
    }

    companion object {
        private const val PREFS = "cfg"
        val DEFAULT_NAMES = listOf(
            "Camera 03", "Cam 1", "Camera 01", "Camera 02", "Camera 01", "Camera 01", "Camera 01"
        )

        fun load(c: Context): Config {
            val sp = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val names = sp.getString("names", null)
                ?.split("\n")?.map { it.trim() }?.filter { it.isNotEmpty() }
                ?: DEFAULT_NAMES
            return Config(
                ip = sp.getString("ip", "192.168.1.16") ?: "",
                port = sp.getInt("port", 554),
                user = sp.getString("user", "admin") ?: "",
                pass = sp.getString("pass", "") ?: "",
                names = names,
                autoStart = sp.getBoolean("auto", false)
            )
        }

        fun save(c: Context, cfg: Config) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("ip", cfg.ip)
                .putInt("port", cfg.port)
                .putString("user", cfg.user)
                .putString("pass", cfg.pass)
                .putString("names", cfg.names.joinToString("\n"))
                .putBoolean("auto", cfg.autoStart)
                .apply()
        }
    }
}
