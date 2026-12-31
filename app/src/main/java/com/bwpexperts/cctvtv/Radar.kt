package com.bwpexperts.cctvtv

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.util.Base64
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Calendar
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/** One radar zone: a free shape drawn on a camera picture. Points are 0..1 of the picture. */
data class RadarZone(val cam: Int, var name: String, val pts: MutableList<Pair<Float, Float>>) {

    /** Is the point inside the shape? (ray casting) */
    fun contains(x: Float, y: Float): Boolean {
        var inside = false
        var j = pts.size - 1
        for (i in pts.indices) {
            val (xi, yi) = pts[i]
            val (xj, yj) = pts[j]
            if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi + 1e-9f) + xi) inside = !inside
            j = i
        }
        return inside
    }

    /** A person counts as "in the zone" when their feet or body centre is inside the shape. */
    fun hits(box: RectF): Boolean {
        val cx = box.centerX()
        return contains(cx, box.bottom) || contains(cx, box.centerY()) ||
            contains(box.left + box.width() * 0.25f, box.bottom) || contains(box.right - box.width() * 0.25f, box.bottom)
    }

    fun toJson(): JSONObject = JSONObject().put("cam", cam).put("name", name)
        .put("pts", JSONArray().apply { pts.forEach { put(it.first.toDouble()); put(it.second.toDouble()) } })

    companion object {
        fun fromJson(o: JSONObject): RadarZone {
            val a = o.optJSONArray("pts") ?: JSONArray()
            val p = ArrayList<Pair<Float, Float>>()
            var i = 0
            while (i + 1 < a.length()) { p.add(a.getDouble(i).toFloat() to a.getDouble(i + 1).toFloat()); i += 2 }
            return RadarZone(o.optInt("cam"), o.optString("name", "Zone"), p)
        }
    }
}

/** Radar, siren and WhatsApp settings (own file, separate from the main settings). */
class RadarConfig(private val c: Context) {
    private val sp = c.getSharedPreferences("radar", Context.MODE_PRIVATE)

    var mode: String get() = sp.getString("mode", "auto") ?: "auto"; set(v) = put("mode", v)   // auto | on | off
    var start: String get() = sp.getString("start", "22:00") ?: "22:00"; set(v) = put("start", v)
    var end: String get() = sp.getString("end", "06:00") ?: "06:00"; set(v) = put("end", v)
    var dwellSec: Int get() = sp.getInt("dwell", 0); set(v) = sp.edit().putInt("dwell", v).apply()
    var cooldownSec: Int get() = sp.getInt("cool", 120); set(v) = sp.edit().putInt("cool", v).apply()
    var tvBeep: Boolean get() = sp.getBoolean("beep", true); set(v) = sp.edit().putBoolean("beep", v).apply()
    var tvFull: Boolean get() = sp.getBoolean("full", false); set(v) = sp.edit().putBoolean("full", v).apply()

    // siren: none | sonoff_diy | sonoff_lan | shelly | tasmota | url
    var sirenType: String get() = sp.getString("sType", "none") ?: "none"; set(v) = put("sType", v)
    var sirenIp: String get() = sp.getString("sIp", "") ?: ""; set(v) = put("sIp", v)
    var sirenDevId: String get() = sp.getString("sId", "") ?: ""; set(v) = put("sId", v)
    var sirenDevKey: String get() = sp.getString("sKey", "") ?: ""; set(v) = put("sKey", v)
    var sirenOnUrl: String get() = sp.getString("sOn", "") ?: ""; set(v) = put("sOn", v)
    var sirenOffUrl: String get() = sp.getString("sOff", "") ?: ""; set(v) = put("sOff", v)
    var sirenSec: Int get() = sp.getInt("sSec", 60); set(v) = sp.edit().putInt("sSec", v).apply()
    var sirenAuto: Boolean get() = sp.getBoolean("sAuto", true); set(v) = sp.edit().putBoolean("sAuto", v).apply()

    // WhatsApp alerts through the user's own WhatsApp bot portal
    var waUrl: String get() = sp.getString("waUrl", "") ?: ""; set(v) = put("waUrl", v)
    var waKey: String get() = sp.getString("waKey", "") ?: ""; set(v) = put("waKey", v)
    var waNumbers: String get() = sp.getString("waNum", "") ?: ""; set(v) = put("waNum", v)
    val waReady get() = waUrl.isNotBlank() && waNumbers.isNotBlank()

    // phone alarm app ("CCTV Alarm"): push through ntfy on a secret topic
    var phoneOn: Boolean get() = sp.getBoolean("phOn", true); set(v) = sp.edit().putBoolean("phOn", v).apply()
    var phoneServer: String get() = (sp.getString("phSrv", "") ?: "").ifBlank { "https://ntfy.sh" }; set(v) = put("phSrv", v.trim().trimEnd('/'))
    val phoneCode: String get() {
        var c = sp.getString("phCode", "") ?: ""
        if (c.isBlank()) {
            val r = java.security.SecureRandom()
            c = (1..12).map { "abcdefghjkmnpqrstuvwxyz23456789"[r.nextInt(31)] }.joinToString("")
            put("phCode", c)
        }
        return c
    }
    fun newPhoneCode() = sp.edit().remove("phCode").apply()
    val phoneCodePretty get() = phoneCode.chunked(4).joinToString("-")
    val phonePairLink get() = "hcctvalarm://pair?code=$phoneCode&server=" + java.net.URLEncoder.encode(phoneServer, "UTF-8")
    val sirenReady get() = sirenType != "none" && (sirenType == "url" && sirenOnUrl.isNotBlank() || sirenType != "url" && sirenIp.isNotBlank())

    private fun put(k: String, v: String) = sp.edit().putString(k, v).apply()

    fun zones(profileId: String): MutableList<RadarZone> {
        val a = try { JSONArray(sp.getString("zones_$profileId", "[]")) } catch (_: Exception) { JSONArray() }
        return (0 until a.length()).map { RadarZone.fromJson(a.getJSONObject(it)) }.filter { it.pts.size >= 3 }.toMutableList()
    }

    fun saveZones(profileId: String, z: List<RadarZone>) {
        sp.edit().putString("zones_$profileId", JSONArray().apply { z.forEach { put(it.toJson()) } }.toString()).apply()
    }

    private fun mins(s: String): Int {
        val p = s.split(':')
        return (p.getOrNull(0)?.toIntOrNull() ?: 0) * 60 + (p.getOrNull(1)?.toIntOrNull() ?: 0)
    }

    fun inHours(now: Long = System.currentTimeMillis()): Boolean {
        val c = Calendar.getInstance().apply { timeInMillis = now }
        val m = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
        val s = mins(start); val e = mins(end)
        return if (s == e) true else if (s < e) m in s until e else m >= s || m < e
    }

    /** Is the radar watching right now? */
    fun active(now: Long = System.currentTimeMillis()) = when (mode) {
        "on" -> true
        "off" -> false
        else -> inHours(now)
    }

    val modeLabel get() = when (mode) {
        "on" -> "ON all the time"
        "off" -> "OFF"
        else -> "Auto · $start – $end"
    }
}

object Radar {

    val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .build()

    /** Picture with the zone (red) and the person (yellow) drawn on it, as JPEG. */
    fun annotate(jpeg: ByteArray, zone: RadarZone, people: List<RectF>): ByteArray {
        val src = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size) ?: return jpeg
        val bmp = src.copy(Bitmap.Config.ARGB_8888, true)
        val cv = Canvas(bmp)
        val w = bmp.width.toFloat(); val h = bmp.height.toFloat()
        val sw = (w / 300f).coerceAtLeast(2f)
        val path = Path()
        zone.pts.forEachIndexed { i, (x, y) -> if (i == 0) path.moveTo(x * w, y * h) else path.lineTo(x * w, y * h) }
        path.close()
        cv.drawPath(path, Paint().apply { color = Color.argb(60, 239, 68, 68); style = Paint.Style.FILL })
        cv.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(239, 68, 68); style = Paint.Style.STROKE; strokeWidth = sw })
        val pb = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(250, 204, 21); style = Paint.Style.STROKE; strokeWidth = sw }
        for (b in people) cv.drawRect(b.left * w, b.top * h, b.right * w, b.bottom * h, pb)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, 85, out)
        bmp.recycle(); src.recycle()
        return out.toByteArray()
    }

    // ---------------------------------------------------------------- siren (Wi-Fi relay)

    /** Switches the siren relay. Call from a background thread. Returns an error text or null. */
    fun siren(cfg: RadarConfig, on: Boolean, sec: Int = 0): String? = try {
        val ip = cfg.sirenIp.trim().removePrefix("http://").trimEnd('/')
        val st = if (on) "on" else "off"
        when (cfg.sirenType) {
            "sonoff_diy" -> {
                // Sonoff DIY mode (MINI R2/R3, Basic R3, RF R3): plain HTTP on port 8081
                val host = if (ip.contains(':')) ip else "$ip:8081"
                if (on && sec > 0) try {
                    // the switch also turns itself off after [sec] (safe even if the TV loses power)
                    post("http://$host/zeroconf/pulse", JSONObject().put("deviceid", cfg.sirenDevId.trim())
                        .put("data", JSONObject().put("pulse", "on").put("pulseWidth", ((sec * 1000) / 500) * 500)).toString())
                } catch (_: Exception) {}
                val body = JSONObject().put("deviceid", cfg.sirenDevId.trim())
                    .put("data", JSONObject().put("switch", st)).toString()
                post("http://$host/zeroconf/switch", body)
            }
            "sonoff_lan" -> {
                // eWeLink LAN mode (newer Sonoff, e.g. Basic R4): same API, data encrypted with the device key
                val host = if (ip.contains(':')) ip else "$ip:8081"
                val key = MessageDigest.getInstance("MD5").digest(cfg.sirenDevKey.trim().toByteArray())
                val iv = ByteArray(16).also { SecureRandom().nextBytes(it) }
                val ci = Cipher.getInstance("AES/CBC/PKCS5Padding")
                ci.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
                val enc = ci.doFinal(JSONObject().put("switch", st).toString().toByteArray())
                val body = JSONObject()
                    .put("sequence", System.currentTimeMillis().toString())
                    .put("deviceid", cfg.sirenDevId.trim())
                    .put("selfApikey", "123")
                    .put("iv", Base64.encodeToString(iv, Base64.NO_WRAP))
                    .put("encrypt", true)
                    .put("data", Base64.encodeToString(enc, Base64.NO_WRAP))
                    .toString()
                post("http://$host/zeroconf/switch", body)
            }
            "shelly" -> try {
                get("http://$ip/relay/0?turn=$st")
            } catch (_: Exception) {
                get("http://$ip/rpc/Switch.Set?id=0&on=$on")   // Shelly Gen2 / Gen3
            }
            "tasmota" -> get("http://$ip/cm?cmnd=Power%20" + if (on) "On" else "Off")
            "url" -> {
                val u = if (on) cfg.sirenOnUrl else cfg.sirenOffUrl
                if (u.isNotBlank()) get(u.trim())
            }
            else -> throw IllegalStateException("No siren set up")
        }
        null
    } catch (e: Exception) {
        e.message ?: e.javaClass.simpleName
    }

    private fun post(url: String, json: String) {
        http.newCall(Request.Builder().url(url).post(json.toRequestBody("application/json".toMediaType())).build())
            .execute().use { r ->
                val s = r.body?.string() ?: ""
                if (!r.isSuccessful) throw Exception("HTTP ${r.code}")
                val err = try { JSONObject(s).optInt("error", 0) } catch (_: Exception) { 0 }
                if (err != 0) throw Exception("relay error $err")
            }
    }

    private fun get(url: String) {
        http.newCall(Request.Builder().url(url).get().build()).execute().use { r ->
            if (!r.isSuccessful) throw Exception("HTTP ${r.code}")
        }
    }

    // ---------------------------------------------------------------- phone alarm app

    /** Makes the paired phones ring (CCTV Alarm app). Call from a background thread. */
    fun phoneAlarm(cfg: RadarConfig, title: String, text: String) {
        val req = Request.Builder().url(cfg.phoneServer + "/hcctv-" + cfg.phoneCode)
            .header("Title", title.replace(Regex("[^\\x20-\\x7E]"), "").trim().ifBlank { "CCTV alarm" })
            .header("Priority", "5")
            .header("Tags", "rotating_light")
            .post(text.toRequestBody("text/plain; charset=utf-8".toMediaType()))
            .build()
        http.newCall(req).execute().use { r -> if (!r.isSuccessful) throw Exception("phone alarm server: HTTP ${r.code}") }
    }

    // ---------------------------------------------------------------- WhatsApp (user's bot portal)

    fun numbers(s: String) = s.split(',', ';', ' ', '\n').map { it.trim().removePrefix("+") }.filter { it.length >= 6 }

    /**
     * Sends a WhatsApp message (and photo) through the user's WhatsApp bot portal.
     * POST <url>  {"key","action":"send","to":["92300..."],"text","image"(base64 jpeg, optional)}
     */
    fun waSend(cfg: RadarConfig, text: String, jpeg: ByteArray?, to: List<String>? = null) {
        if (cfg.waUrl.isBlank()) return
        val body = JSONObject().put("key", cfg.waKey).put("action", "send")
            .put("to", JSONArray((to ?: numbers(cfg.waNumbers))))
            .put("text", text)
        if (jpeg != null) body.put("image", Base64.encodeToString(jpeg, Base64.NO_WRAP))
        http.newCall(Request.Builder().url(cfg.waUrl.trim()).header("X-Api-Key", cfg.waKey)
            .post(body.toString().toRequestBody("application/json".toMediaType())).build())
            .execute().use { r -> if (!r.isSuccessful) throw Exception("WhatsApp portal: HTTP ${r.code}") }
    }

    /**
     * Commands typed to the WhatsApp bot (e.g. "radar off") waiting for this TV.
     * POST <url>  {"key","action":"poll"}  ->  {"commands":[{"from":"92300...","text":"radar off"}]}
     */
    fun waPoll(cfg: RadarConfig): List<Pair<String, String>> {
        if (cfg.waUrl.isBlank()) return emptyList()
        val body = JSONObject().put("key", cfg.waKey).put("action", "poll").toString()
        http.newCall(Request.Builder().url(cfg.waUrl.trim()).header("X-Api-Key", cfg.waKey)
            .post(body.toRequestBody("application/json".toMediaType())).build()).execute().use { r ->
            if (!r.isSuccessful) return emptyList()
            val a = try { JSONObject(r.body?.string() ?: "{}").optJSONArray("commands") } catch (_: Exception) { null } ?: return emptyList()
            return (0 until a.length()).map { a.getJSONObject(it) }.map { it.optString("from") to it.optString("text") }
        }
    }
}
