package com.bwpexperts.cctvtv

import android.content.Context
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** One NVR (the app can hold several: home, shop, ...). */
data class NvrProfile(
    val id: String,
    var label: String,
    var ip: String,
    var rtspPort: Int,
    var httpPort: Int,
    var user: String,
    var pass: String,
    var names: MutableList<String>,
    var channels: MutableList<Int>,
    var camIps: MutableList<String> = mutableListOf(),  // camera IPs (for day/night + light control)
    var camPass: String = "",                            // camera password if different from the NVR
    var noAlert: MutableList<Int> = mutableListOf(),     // cameras that never send alerts
    var hdCams: MutableList<Int> = mutableListOf()       // cameras that always use the HD (main) stream
) {
    fun camIp(i: Int): String = camIps.getOrNull(i) ?: ""

    /** Same login, pointed at the camera itself (for image / light settings). */
    fun cameraProfile(i: Int): NvrProfile? {
        val ip = camIp(i)
        if (ip.isBlank()) return null
        return NvrProfile(id, label, ip, 554, 80, user, camPass.ifBlank { pass }, names, channels)
    }

    val isSet: Boolean
        get() = ip.isNotBlank() && user.isNotBlank() && pass.isNotBlank() && names.isNotEmpty()

    /** NVR channel number (D1 = 1) of camera index i. */
    fun ch(i: Int): Int = channels.getOrNull(i) ?: (i + 1)

    private fun auth() = Uri.encode(user) + ":" + Uri.encode(pass)

    fun liveUrl(i: Int, sub: Boolean): String =
        "rtsp://${auth()}@$ip:$rtspPort/Streaming/Channels/${ch(i) * 100 + if (sub) 2 else 1}"

    fun playbackUrl(i: Int, startMs: Long): String {
        val f = SimpleDateFormat("yyyyMMdd'T'HHmmss'Z'", Locale.US)
        return "rtsp://${auth()}@$ip:$rtspPort/Streaming/tracks/${ch(i) * 100 + 1}?starttime=${f.format(Date(startMs))}"
    }

    fun normalize() {
        while (channels.size < names.size) channels.add((channels.maxOrNull() ?: 0) + 1)
        while (channels.size > names.size) channels.removeAt(channels.size - 1)
    }

    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("label", label).put("ip", ip)
        .put("rtspPort", rtspPort).put("httpPort", httpPort)
        .put("user", user).put("pass", pass)
        .put("names", JSONArray(names)).put("channels", JSONArray(channels))
        .put("camIps", JSONArray(camIps)).put("camPass", camPass)
        .put("noAlert", JSONArray(noAlert))
        .put("hdCams", JSONArray(hdCams))

    companion object {
        val DEFAULT_NAMES = listOf("Camera 03", "Cam 1", "Camera 01", "Camera 02", "Camera 01", "Camera 01", "Camera 01")

        fun fromJson(o: JSONObject): NvrProfile {
            val n = o.optJSONArray("names") ?: JSONArray()
            val c = o.optJSONArray("channels") ?: JSONArray()
            val ci = o.optJSONArray("camIps") ?: JSONArray()
            val na = o.optJSONArray("noAlert") ?: JSONArray()
            val hc = o.optJSONArray("hdCams") ?: JSONArray()
            val p = NvrProfile(
                id = o.optString("id", "p" + System.currentTimeMillis()),
                label = o.optString("label", "NVR"),
                ip = o.optString("ip", ""),
                rtspPort = o.optInt("rtspPort", 554),
                httpPort = o.optInt("httpPort", 80),
                user = o.optString("user", "admin"),
                pass = o.optString("pass", ""),
                names = (0 until n.length()).map { n.optString(it) }.toMutableList(),
                channels = (0 until c.length()).map { c.optInt(it) }.toMutableList(),
                camIps = (0 until ci.length()).map { ci.optString(it) }.toMutableList(),
                camPass = o.optString("camPass", ""),
                noAlert = (0 until na.length()).map { na.optInt(it) }.toMutableList(),
                hdCams = (0 until hc.length()).map { hc.optInt(it) }.toMutableList()
            )
            p.normalize()
            return p
        }

        fun blank() = NvrProfile(
            "p" + System.currentTimeMillis(), "New NVR", "", 554, 80, "admin", "",
            mutableListOf(), mutableListOf()
        )
    }
}

data class AppSettings(
    var pin: String = "",
    var tourSec: Int = 15,
    var motionFocus: Boolean = true,
    var offlineAlert: Boolean = true,
    var autoStart: Boolean = false,
    var hdGrid: Boolean = false,   // main (HD) stream in every box
    var enhance: Boolean = true,   // contrast + colour boost (GPU)
    var bigHd: Boolean = true,     // big box uses the HD main stream
    var tgOn: Boolean = false,     // Telegram alerts
    var tgToken: String = "",
    var tgChat: String = "",
    var tgRelay: String = "",       // Telegram relay address (blank = api.telegram.org)
    var tgNightOnly: Boolean = false,
    var nightStart: String = "23:00",
    var nightEnd: String = "06:00",
    var nightAlarm: Boolean = true, // alarm sound on the TV at night
    var nightFull: Boolean = true,  // camera goes full screen at night
    var armMode: String = "auto",   // auto = follow night schedule, away = alerts all day, home = no alerts
    var summaryOn: Boolean = true,  // daily Telegram summary
    var summaryTime: String = "08:00",
    var dimNight: Boolean = false,  // dim the screen at night after 5 min without remote use
    var pipOnLeave: Boolean = false, // keep a small camera view when leaving the app (picture in picture)
    var personFilter: String = "off", // off / person / person_vehicle: only alert when the snapshot shows one
    var alertClip: Boolean = false,  // send a 10-second video clip with Telegram alerts
    var schedTimes: String = "",     // scheduled photos, e.g. "07:00, 19:00"
    var schedCams: String = "all",   // which cameras for scheduled photos ("all" or "1, 3")
    var weeklyOn: Boolean = true,    // weekly report every Sunday
    var webSite: String = "",        // online view website, e.g. https://tg.bwpexperts.com
    var webKey: String = "",         // online view upload key (from the WordPress plugin)
    var swSmall: Boolean = true      // decode small boxes in software (TVs have few hardware decoders)
) {
    fun schedMinutes(): List<Pair<String, Int>> =
        schedTimes.split(',', ';', ' ').map { it.trim() }.filter { it.isNotEmpty() }.mapNotNull { t -> mins(t)?.let { t to it } }

    val webReady get() = webSite.isNotBlank() && webKey.isNotBlank()

    fun telegramAllowed(now: Long = System.currentTimeMillis()) =
        telegramReady && armMode != "home" && (armMode == "away" || !tgNightOnly || isNight(now))

    fun alarmAllowed(now: Long = System.currentTimeMillis()) = armMode != "home" && isNight(now)

    fun summaryMinutes(): Int? = mins(summaryTime)

    val armLabel get() = when (armMode) { "away" -> "Away (alerts all day)"; "home" -> "Home (alerts off)"; else -> "Auto (night schedule)" }

    private fun mins(t: String): Int? {
        val p = t.trim().split(":")
        val h = p.getOrNull(0)?.toIntOrNull() ?: return null
        val m = p.getOrNull(1)?.toIntOrNull() ?: 0
        return if (h in 0..23 && m in 0..59) h * 60 + m else null
    }

    fun validTime(t: String) = mins(t) != null

    /** Inside the night hours (works across midnight, e.g. 23:00 - 06:00). */
    fun isNight(nowMs: Long = System.currentTimeMillis()): Boolean {
        val s = mins(nightStart) ?: return false
        val e = mins(nightEnd) ?: return false
        val c = java.util.Calendar.getInstance().apply { timeInMillis = nowMs }
        val n = c.get(java.util.Calendar.HOUR_OF_DAY) * 60 + c.get(java.util.Calendar.MINUTE)
        return if (s <= e) n in s until e else n >= s || n < e
    }

    val telegramReady get() = tgOn && tgToken.isNotBlank() && tgChat.isNotBlank()
}

object Store {
    private const val P = "store"

    fun profiles(c: Context): MutableList<NvrProfile> {
        val sp = c.getSharedPreferences(P, Context.MODE_PRIVATE)
        sp.getString("profiles", null)?.let { raw ->
            try {
                val arr = JSONArray(raw)
                val l = (0 until arr.length()).map { NvrProfile.fromJson(arr.getJSONObject(it)) }.toMutableList()
                // the home NVR's camera IPs, known from the first setup
                l.forEach {
                    if (it.id == "home" && it.camIps.isEmpty() && it.ip == "192.168.1.16")
                        it.camIps = mutableListOf("192.168.1.47", "192.168.1.46", "192.168.1.64", "192.168.1.48", "192.168.1.2", "192.168.1.3", "192.168.1.4")
                }
                if (l.isNotEmpty()) return l
            } catch (_: Exception) {
            }
        }
        // first run, or upgrade from v1.x (single NVR settings)
        val old = c.getSharedPreferences("cfg", Context.MODE_PRIVATE)
        val names = old.getString("names", null)
            ?.split("\n")?.map { it.trim() }?.filter { it.isNotEmpty() }?.toMutableList()
            ?: NvrProfile.DEFAULT_NAMES.toMutableList()
        val p = NvrProfile(
            "home", "Home",
            old.getString("ip", "192.168.1.16") ?: "",
            old.getInt("port", 554), 80,
            old.getString("user", "admin") ?: "",
            old.getString("pass", "") ?: "",
            names, names.indices.map { it + 1 }.toMutableList(),
            mutableListOf("192.168.1.47", "192.168.1.46", "192.168.1.64", "192.168.1.48", "192.168.1.2", "192.168.1.3", "192.168.1.4")
        )
        val l = mutableListOf(p)
        saveProfiles(c, l)
        return l
    }

    fun saveProfiles(c: Context, list: List<NvrProfile>) {
        val arr = JSONArray()
        list.forEach { it.normalize(); arr.put(it.toJson()) }
        c.getSharedPreferences(P, Context.MODE_PRIVATE).edit().putString("profiles", arr.toString()).apply()
    }

    fun activeIndex(c: Context): Int = c.getSharedPreferences(P, Context.MODE_PRIVATE).getInt("active", 0)

    fun setActive(c: Context, i: Int) {
        c.getSharedPreferences(P, Context.MODE_PRIVATE).edit().putInt("active", i).apply()
    }

    fun active(c: Context): NvrProfile {
        val l = profiles(c)
        return l[activeIndex(c).coerceIn(0, l.size - 1)]
    }

    fun updateActive(c: Context, p: NvrProfile) {
        val l = profiles(c)
        val i = l.indexOfFirst { it.id == p.id }
        if (i >= 0) l[i] = p else l.add(p)
        saveProfiles(c, l)
    }

    fun app(c: Context): AppSettings {
        val sp = c.getSharedPreferences(P, Context.MODE_PRIVATE)
        val oldAuto = c.getSharedPreferences("cfg", Context.MODE_PRIVATE).getBoolean("auto", false)
        return AppSettings(
            pin = sp.getString("pin", "") ?: "",
            tourSec = sp.getInt("tourSec", 15),
            motionFocus = sp.getBoolean("motionFocus", true),
            offlineAlert = sp.getBoolean("offlineAlert", true),
            autoStart = sp.getBoolean("autoStart", oldAuto),
            hdGrid = sp.getBoolean("hdGrid", false),
            enhance = sp.getBoolean("enhance", true),
            bigHd = sp.getBoolean("bigHd", true),
            tgOn = sp.getBoolean("tgOn", false),
            tgToken = sp.getString("tgToken", "") ?: "",
            tgChat = sp.getString("tgChat", "") ?: "",
            tgRelay = sp.getString("tgRelay", "") ?: "",
            tgNightOnly = sp.getBoolean("tgNightOnly", false),
            nightStart = sp.getString("nightStart", "23:00") ?: "23:00",
            nightEnd = sp.getString("nightEnd", "06:00") ?: "06:00",
            nightAlarm = sp.getBoolean("nightAlarm", true),
            nightFull = sp.getBoolean("nightFull", true),
            armMode = sp.getString("armMode", "auto") ?: "auto",
            summaryOn = sp.getBoolean("summaryOn", true),
            summaryTime = sp.getString("summaryTime", "08:00") ?: "08:00",
            dimNight = sp.getBoolean("dimNight", false),
            pipOnLeave = sp.getBoolean("pipOnLeave2", false),
            personFilter = sp.getString("personFilter", "off") ?: "off",
            alertClip = sp.getBoolean("alertClip", false),
            schedTimes = sp.getString("schedTimes", "") ?: "",
            schedCams = sp.getString("schedCams", "all") ?: "all",
            weeklyOn = sp.getBoolean("weeklyOn", true),
            webSite = sp.getString("webSite", "") ?: "",
            webKey = sp.getString("webKey", "") ?: "",
            swSmall = sp.getBoolean("swSmall", true)
        )
    }

    fun saveApp(c: Context, a: AppSettings) {
        c.getSharedPreferences(P, Context.MODE_PRIVATE).edit()
            .putString("pin", a.pin)
            .putInt("tourSec", a.tourSec.coerceIn(5, 600))
            .putBoolean("motionFocus", a.motionFocus)
            .putBoolean("offlineAlert", a.offlineAlert)
            .putBoolean("autoStart", a.autoStart)
            .putBoolean("hdGrid", a.hdGrid)
            .putBoolean("enhance", a.enhance)
            .putBoolean("bigHd", a.bigHd)
            .putBoolean("tgOn", a.tgOn)
            .putString("tgToken", a.tgToken)
            .putString("tgChat", a.tgChat)
            .putString("tgRelay", a.tgRelay)
            .putBoolean("tgNightOnly", a.tgNightOnly)
            .putString("nightStart", a.nightStart)
            .putString("nightEnd", a.nightEnd)
            .putBoolean("nightAlarm", a.nightAlarm)
            .putBoolean("nightFull", a.nightFull)
            .putString("armMode", a.armMode)
            .putBoolean("summaryOn", a.summaryOn)
            .putString("summaryTime", a.summaryTime)
            .putBoolean("dimNight", a.dimNight)
            .putBoolean("pipOnLeave2", a.pipOnLeave)
            .putString("personFilter", a.personFilter)
            .putBoolean("alertClip", a.alertClip)
            .putString("schedTimes", a.schedTimes)
            .putString("schedCams", a.schedCams)
            .putBoolean("weeklyOn", a.weeklyOn)
            .putString("webSite", a.webSite)
            .putString("webKey", a.webKey)
            .putBoolean("swSmall", a.swSmall)
            .apply()
    }
}

data class CamEvent(val time: Long, val cam: Int, val type: String)

/** Alerts received while the app runs (newest first, last 300). */
object EventLog {
    private fun key(pid: String) = "events_$pid"

    fun list(c: Context, pid: String): List<CamEvent> {
        val raw = c.getSharedPreferences("events", Context.MODE_PRIVATE).getString(key(pid), null) ?: return emptyList()
        return try {
            val a = JSONArray(raw)
            (0 until a.length()).map {
                val o = a.getJSONObject(it)
                CamEvent(o.getLong("t"), o.getInt("c"), o.getString("y"))
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun add(c: Context, pid: String, cam: Int, type: String) {
        val l = ArrayList(list(c, pid))
        l.add(0, CamEvent(System.currentTimeMillis(), cam, type))
        while (l.size > 300) l.removeAt(l.size - 1)
        val a = JSONArray()
        l.forEach { a.put(JSONObject().put("t", it.time).put("c", it.cam).put("y", it.type)) }
        c.getSharedPreferences("events", Context.MODE_PRIVATE).edit().putString(key(pid), a.toString()).apply()
    }

    fun clear(c: Context, pid: String) {
        c.getSharedPreferences("events", Context.MODE_PRIVATE).edit().remove(key(pid)).apply()
    }
}
