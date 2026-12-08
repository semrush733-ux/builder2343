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

    /** Long-polls new messages for the bot (waits up to [timeoutSec]). */
    fun getUpdates(token: String, offset: Long, timeoutSec: Int): org.json.JSONArray {
        val c = URL("https://api.telegram.org/bot$token/getUpdates?timeout=$timeoutSec&offset=$offset")
            .openConnection() as HttpURLConnection
        c.connectTimeout = 10000
        c.readTimeout = (timeoutSec + 15) * 1000
        return JSONObject(readAll(c)).optJSONArray("result") ?: org.json.JSONArray()
    }

    /** Downloads a file someone sent to the bot. */
    fun downloadFile(token: String, fileId: String): ByteArray {
        val c = api(token, "getFile?file_id=" + URLEncoder.encode(fileId, "UTF-8")).openConnection() as HttpURLConnection
        c.connectTimeout = 10000
        c.readTimeout = 20000
        val path = JSONObject(readAll(c)).getJSONObject("result").getString("file_path")
        val d = URL("https://api.telegram.org/file/bot$token/$path").openConnection() as HttpURLConnection
        d.connectTimeout = 10000
        d.readTimeout = 60000
        try { return d.inputStream.readBytes() } finally { d.disconnect() }
    }

    /** Any file (video clip, backup) with a caption. */
    fun sendDocument(token: String, chat: String, bytes: ByteArray, fileName: String, caption: String, mime: String) {
        val boundary = "----HomeCCTV" + System.currentTimeMillis()
        val out = ByteArrayOutputStream()
        fun field(name: String, value: String) {
            out.write("--$boundary\r\nContent-Disposition: form-data; name=\"$name\"\r\n\r\n$value\r\n".toByteArray())
        }
        field("chat_id", chat)
        field("caption", caption)
        out.write("--$boundary\r\nContent-Disposition: form-data; name=\"document\"; filename=\"$fileName\"\r\nContent-Type: $mime\r\n\r\n".toByteArray())
        out.write(bytes)
        out.write("\r\n--$boundary--\r\n".toByteArray())
        val all = out.toByteArray()
        val c = api(token, "sendDocument").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.connectTimeout = 10000
        c.readTimeout = 120000
        c.doOutput = true
        c.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
        c.setFixedLengthStreamingMode(all.size)
        c.outputStream.use { it.write(all) }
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
