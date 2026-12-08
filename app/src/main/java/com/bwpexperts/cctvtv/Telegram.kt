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

    /**
     * Many home connections have no working IPv6. Android tried Telegram's IPv6 address first
     * and timed out, so normal IPv4 addresses go first and IPv6 is only a fallback.
     */
    private val ipv4First = object : Dns {
        override fun lookup(hostname: String): List<InetAddress> {
            val all = InetAddress.getAllByName(hostname).toList()
            return all.filterIsInstance<Inet4Address>() + all.filter { it !is Inet4Address }
        }
    }

    private val client = OkHttpClient.Builder()
        .dns(ipv4First)
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(40, TimeUnit.SECONDS)
        .writeTimeout(120, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    private fun url(token: String, method: String) = "https://api.telegram.org/bot$token/$method"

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

    fun sendMessage(token: String, chat: String, text: String) {
        val body = FormBody.Builder().add("chat_id", chat).add("text", text).build()
        call(Request.Builder().url(url(token, "sendMessage")).post(body).build())
    }

    /** Photo with caption; falls back to a text message when there is no picture. */
    fun sendPhoto(token: String, chat: String, caption: String, jpeg: ByteArray?) {
        if (jpeg == null || jpeg.isEmpty()) {
            sendMessage(token, chat, caption)
            return
        }
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("chat_id", chat)
            .addFormDataPart("caption", caption)
            .addFormDataPart("photo", "snapshot.jpg", jpeg.toRequestBody("image/jpeg".toMediaType()))
            .build()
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

    /** Long-polls new messages for the bot (waits up to [timeoutSec]). */
    fun getUpdates(token: String, offset: Long, timeoutSec: Int): JSONArray {
        val s = call(Request.Builder().url(url(token, "getUpdates?timeout=$timeoutSec&offset=$offset")).build())
        return JSONObject(s).optJSONArray("result") ?: JSONArray()
    }

    /** Downloads a file someone sent to the bot. */
    fun downloadFile(token: String, fileId: String): ByteArray {
        val s = call(Request.Builder().url(url(token, "getFile?file_id=$fileId")).build())
        val path = JSONObject(s).getJSONObject("result").getString("file_path")
        client.newCall(Request.Builder().url("https://api.telegram.org/file/bot$token/$path").build()).execute().use { r ->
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
