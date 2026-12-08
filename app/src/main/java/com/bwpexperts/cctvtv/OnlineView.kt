package com.bwpexperts.cctvtv

import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/**
 * Online view: while someone has the camera page open on the website, the TV sends
 * a fresh picture of every camera to it, over and over. When nobody watches, it only
 * asks every few seconds whether someone is watching (almost no data).
 */
class OnlineView(
    private val api: Isapi,
    site: String,
    private val key: String,
    private val cams: () -> List<Triple<Int, String, Int>>   // (camera index, label, NVR channel)
) {
    private val base = Telegram.normalize(site).let { if (it == Telegram.DEFAULT_BASE) "" else it }
    @Volatile private var running = false
    private var t: Thread? = null
    private val subWorks = HashMap<Int, Boolean>()   // channel -> sub stream picture works

    private val http = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .writeTimeout(20, TimeUnit.SECONDS)
        .build()

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private fun watching(): Boolean {
        val req = Request.Builder().url("$base/wp-json/hcctv/v1/cam/wanted?key=${enc(key)}").build()
        http.newCall(req).execute().use { r ->
            if (!r.isSuccessful) return false
            return JSONObject(r.body?.string() ?: "{}").optBoolean("active", false)
        }
    }

    /** Smaller sub-stream picture when the NVR has it (faster), else the main one. */
    private fun picture(ch: Int): ByteArray? {
        if (subWorks[ch] != false) {
            try {
                val b = api.getBytes("/ISAPI/Streaming/channels/${ch * 100 + 2}/picture")
                if (b.size > 1000) { subWorks[ch] = true; return b }
            } catch (_: Exception) {
            }
            subWorks[ch] = false
        }
        return try { api.snapshot(ch) } catch (_: Exception) { null }
    }

    private fun upload(cam: Int, label: String, total: Int, jpeg: ByteArray) {
        val url = "$base/wp-json/hcctv/v1/cam/upload?key=${enc(key)}&cam=$cam&total=$total&name=${enc(label)}"
        val req = Request.Builder().url(url).post(jpeg.toRequestBody("image/jpeg".toMediaType())).build()
        http.newCall(req).execute().close()
    }

    fun start() {
        if (base.isEmpty()) return
        running = true
        t = Thread {
            while (running) {
                try {
                    if (watching()) {
                        val list = cams()
                        val total = list.size
                        for ((cam, label, ch) in list) {
                            if (!running) break
                            val jpeg = picture(ch) ?: continue
                            upload(cam, label, total, jpeg)
                        }
                        sleep(300)
                    } else {
                        sleep(4000)
                    }
                } catch (_: Exception) {
                    sleep(8000)
                }
            }
        }.apply { isDaemon = true; start() }
    }

    private fun sleep(ms: Long) {
        try { Thread.sleep(ms) } catch (_: InterruptedException) {}
    }

    fun stop() {
        running = false
        t?.interrupt()
        t = null
    }
}
