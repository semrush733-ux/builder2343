package com.bwpexperts.cctvtv

import okhttp3.Dns
import okhttp3.FormBody
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.TimeUnit

/** Sends alerts to the user's own Telegram bot. Call from a background thread. */
object Telegram {

    /** Telegram Bot API's published IPv4 addresses (used if DNS gives none). */
    private val knownIpv4 = listOf("149.154.167.220", "149.154.167.99")

    /** Cloudflare DNS over HTTPS, called by IP so the provider's DNS is not needed. */
    private val dohClient = OkHttpClient.Builder()
        .connectTimeout(6, TimeUnit.SECONDS)
        .readTimeout(6, TimeUnit.SECONDS)
        .build()

    private fun dohIpv4(host: String): List<InetAddress> = try {
        val req = Request.Builder()
            .url("https://1.1.1.1/dns-query?name=$host&type=A")
            .header("accept", "application/dns-json")
            .build()
        dohClient.newCall(req).execute().use { r ->
            val ans = JSONObject(r.body?.string() ?: "{}").optJSONArray("Answer") ?: JSONArray()
            (0 until ans.length()).mapNotNull { i ->
                val a = ans.getJSONObject(i)
                if (a.optInt("type") == 1) InetAddress.getByName(a.getString("data")) else null
            }
        }
    } catch (_: Exception) {
        emptyList()
    }

    /**
     * Some home connections have no working IPv6, and some providers' DNS gives no IPv4 address
     * for api.telegram.org. Order: system IPv4 → Cloudflare DNS IPv4 → known Telegram IPv4 → IPv6.
     */
    private val ipv4First = object : Dns {
        override fun lookup(hostname: String): List<InetAddress> {
            val sys = try { InetAddress.getAllByName(hostname).toList() } catch (_: Exception) { emptyList() }
            val v4 = sys.filterIsInstance<Inet4Address>().toMutableList<InetAddress>()
            if (v4.isEmpty()) v4.addAll(dohIpv4(hostname))
            if (v4.isEmpty() && hostname == "api.telegram.org") v4.addAll(knownIpv4.map { InetAddress.getByName(it) })
            val all = v4 + sys.filter { it !is Inet4Address }
            if (all.isEmpty()) throw java.net.UnknownHostException(hostname)
            return all
        }
    }

    private val client = OkHttpClient.Builder()
        .dns(ipv4First)
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(40, TimeUnit.SECONDS)
        .writeTimeout(120, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    const val DEFAULT_BASE = "https://api.telegram.org"

    /** Telegram API address: the official one, or the user's relay (e.g. a Cloudflare Worker). */
    @Volatile var base = DEFAULT_BASE

    fun normalize(addr: String): String {
        var a = addr.trim().trimEnd('/')
        if (a.isEmpty()) return DEFAULT_BASE
        if (!a.startsWith("http://") && !a.startsWith("https://")) a = "https://$a"
        return a
    }

    fun configure(a: AppSettings) {
        base = normalize(a.tgRelay)
    }

    private fun url(token: String, method: String) = "$base/bot$token/$method"

    private fun call(req: Request): String {
        client.newCall(req).execute().use { r ->
            val s = r.body?.string() ?: ""
            if (!r.isSuccessful) {
                val msg = try { JSONObject(s).optString("description") } catch (_: Exception) { "" }
                throw IOException(if (msg.isNotBlank()) msg else "HTTP ${r.code}")
            }
            return s
        }
    }

    /** "123, 456" -> ["123", "456"] (several family members). */
    fun chats(s: String): List<String> = s.split(',', ';', ' ', '\n').map { it.trim() }.filter { it.isNotEmpty() }

    /** Buttons that stay under the message box in the bot chat. */
    val KEYBOARD: String = org.json.JSONObject().put("resize_keyboard", true).put("is_persistent", true)
        .put("keyboard", org.json.JSONArray()
            .put(org.json.JSONArray().put("📷 Snap all").put("📺 All cameras on TV").put("🔄 Tour"))
            .put(org.json.JSONArray().put("📊 Status").put("🕘 Events").put("☀ Summary"))
            .put(org.json.JSONArray().put("🔔 Away").put("🔕 Home").put("🌙 Auto"))
            .put(org.json.JSONArray().put("🛰 Radar on").put("🛰 Radar off").put("🛰 Radar auto").put("🔇 Siren off")))
        .toString()

    fun radarKeyboard(): String = KEYBOARD

    /** Buttons under a radar alert. */
    fun radarButtons(cam: Int): String = org.json.JSONObject().put("inline_keyboard", org.json.JSONArray()
        .put(org.json.JSONArray()
            .put(org.json.JSONObject().put("text", "📺 Show on TV").put("callback_data", "show:${cam + 1}"))
            .put(org.json.JSONObject().put("text", "📷 New photo").put("callback_data", "snap:${cam + 1}")))
        .put(org.json.JSONArray()
            .put(org.json.JSONObject().put("text", "🚨 Siren ON").put("callback_data", "siren:on"))
            .put(org.json.JSONObject().put("text", "🔇 Siren OFF").put("callback_data", "siren:off"))
            .put(org.json.JSONObject().put("text", "🛰 Radar OFF").put("callback_data", "radar:off")))
    ).toString()

    /** Inline button under an alert: show that camera on the TV / take a new photo. */
    fun alertButtons(cam: Int): String = org.json.JSONObject().put("inline_keyboard", org.json.JSONArray().put(
        org.json.JSONArray()
            .put(org.json.JSONObject().put("text", "📺 Show on TV").put("callback_data", "show:${cam + 1}"))
            .put(org.json.JSONObject().put("text", "📷 New photo").put("callback_data", "snap:${cam + 1}"))
    )).toString()

    fun sendMessage(token: String, chat: String, text: String, markup: String? = null) {
        val b = FormBody.Builder().add("chat_id", chat).add("text", text)
        if (markup != null) b.add("reply_markup", markup)
        val body = b.build()
        call(Request.Builder().url(url(token, "sendMessage")).post(body).build())
    }

    /** Photo with caption; falls back to a text message when there is no picture. */
    fun sendPhoto(token: String, chat: String, caption: String, jpeg: ByteArray?, markup: String? = null) {
        if (jpeg == null || jpeg.isEmpty()) {
            sendMessage(token, chat, caption, markup)
            return
        }
        val mb = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("chat_id", chat)
            .addFormDataPart("caption", caption)
            .addFormDataPart("photo", "snapshot.jpg", jpeg.toRequestBody("image/jpeg".toMediaType()))
        if (markup != null) mb.addFormDataPart("reply_markup", markup)
        val body = mb.build()
        call(Request.Builder().url(url(token, "sendPhoto")).post(body).build())
    }

    /** Any file (video clip, backup) with a caption. */
    fun sendDocument(token: String, chat: String, bytes: ByteArray, fileName: String, caption: String, mime: String) {
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("chat_id", chat)
            .addFormDataPart("caption", caption)
            .addFormDataPart("document", fileName, bytes.toRequestBody(mime.toMediaType()))
            .build()
        call(Request.Builder().url(url(token, "sendDocument")).post(body).build())
    }

    /** Short video clip (plays inside Telegram). */
    fun sendVideo(token: String, chat: String, bytes: ByteArray, caption: String) {
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("chat_id", chat)
            .addFormDataPart("caption", caption)
            .addFormDataPart("supports_streaming", "true")
            .addFormDataPart("video", "clip.mp4", bytes.toRequestBody("video/mp4".toMediaType()))
            .build()
        call(Request.Builder().url(url(token, "sendVideo")).post(body).build())
    }

    fun answerCallback(token: String, id: String, text: String) {
        val body = FormBody.Builder().add("callback_query_id", id).add("text", text).build()
        try { call(Request.Builder().url(url(token, "answerCallbackQuery")).post(body).build()) } catch (_: Exception) {}
    }

    /** Long-polls new messages for the bot (waits up to [timeoutSec]). */
    fun getUpdates(token: String, offset: Long, timeoutSec: Int): JSONArray {
        val s = call(Request.Builder().url(url(token, "getUpdates?timeout=$timeoutSec&offset=$offset")).build())
        return JSONObject(s).optJSONArray("result") ?: JSONArray()
    }

    /** Downloads a file someone sent to the bot. */
    fun downloadFile(token: String, fileId: String): ByteArray {
        val s = call(Request.Builder().url(url(token, "getFile?file_id=$fileId")).build())
        val path = JSONObject(s).getJSONObject("result").getString("file_path")
        client.newCall(Request.Builder().url("$base/file/bot$token/$path").build()).execute().use { r ->
            if (!r.isSuccessful) throw IOException("HTTP ${r.code}")
            return r.body?.bytes() ?: ByteArray(0)
        }
    }

    /** Chat id of the last person who wrote to the bot (send the bot any message first). */
    fun findChatId(token: String): String? {
        val arr = getUpdates(token, 0, 0)
        for (i in arr.length() - 1 downTo 0) {
            val u = arr.getJSONObject(i)
            val msg = u.optJSONObject("message") ?: u.optJSONObject("channel_post") ?: continue
            val chat = msg.optJSONObject("chat") ?: continue
            return chat.opt("id")?.toString()
        }
        return null
    }
}
