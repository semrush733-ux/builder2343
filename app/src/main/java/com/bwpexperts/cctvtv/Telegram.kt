package com.bwpexperts.cctvtv

import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** Sends alerts to the user's own Telegram bot. Call from a background thread. */
object Telegram {

    private fun api(token: String, method: String) = URL("https://api.telegram.org/bot$token/$method")

    private fun readAll(c: HttpURLConnection): String {
        val code = c.responseCode
        val s = (if (code in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.readText() ?: ""
        c.disconnect()
        if (code !in 200..299) {
            val msg = try { JSONObject(s).optString("description") } catch (_: Exception) { "" }
            throw IOException(if (msg.isNotBlank()) msg else "HTTP $code")
        }
        return s
    }

    fun sendMessage(token: String, chat: String, text: String) {
        val c = api(token, "sendMessage").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.connectTimeout = 10000
        c.readTimeout = 15000
        c.doOutput = true
        c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        val body = "chat_id=" + URLEncoder.encode(chat, "UTF-8") + "&text=" + URLEncoder.encode(text, "UTF-8")
        c.outputStream.use { it.write(body.toByteArray()) }
        readAll(c)
    }

    /** Photo with caption; falls back to a text message when there is no picture. */
    fun sendPhoto(token: String, chat: String, caption: String, jpeg: ByteArray?) {
        if (jpeg == null || jpeg.isEmpty()) {
            sendMessage(token, chat, caption)
            return
        }
        val boundary = "----HomeCCTV" + System.currentTimeMillis()
        val out = ByteArrayOutputStream()
        fun field(name: String, value: String) {
            out.write("--$boundary\r\nContent-Disposition: form-data; name=\"$name\"\r\n\r\n$value\r\n".toByteArray())
        }
        field("chat_id", chat)
        field("caption", caption)
        out.write("--$boundary\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"snapshot.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".toByteArray())
        out.write(jpeg)
        out.write("\r\n--$boundary--\r\n".toByteArray())
        val bytes = out.toByteArray()

        val c = api(token, "sendPhoto").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.connectTimeout = 10000
        c.readTimeout = 30000
        c.doOutput = true
        c.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
        c.setFixedLengthStreamingMode(bytes.size)
        c.outputStream.use { it.write(bytes) }
        readAll(c)
    }

    /** Chat id of the last person who wrote to the bot (send the bot any message first). */
    fun findChatId(token: String): String? {
        val c = api(token, "getUpdates").openConnection() as HttpURLConnection
        c.connectTimeout = 10000
        c.readTimeout = 15000
        val arr = JSONObject(readAll(c)).optJSONArray("result") ?: return null
        for (i in arr.length() - 1 downTo 0) {
            val u = arr.getJSONObject(i)
            val msg = u.optJSONObject("message") ?: u.optJSONObject("channel_post") ?: continue
            val chat = msg.optJSONObject("chat") ?: continue
            return chat.opt("id")?.toString()
        }
        return null
    }
}
