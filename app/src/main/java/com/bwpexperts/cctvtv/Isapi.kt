package com.bwpexperts.cctvtv

import android.util.Base64
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.security.SecureRandom

/** Small Hikvision ISAPI client (HTTP + Digest auth). Call from a background thread. */
class Isapi(private val p: NvrProfile) {

    data class Channel(val id: Int, val name: String, val ip: String)

    private val base = "http://${p.ip}:${p.httpPort}"

    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }
    private fun md5(s: String) = hex(MessageDigest.getInstance("MD5").digest(s.toByteArray()))

    private fun parseParams(h: String): Map<String, String> {
        val m = HashMap<String, String>()
        Regex("(\\w+)\\s*=\\s*(?:\"([^\"]*)\"|([^,\\s]+))").findAll(h).forEach {
            val v = if (it.groups[2] != null) it.groupValues[2] else it.groupValues[3]
            m[it.groupValues[1].lowercase()] = v
        }
        return m
    }

    private fun authHeader(challenge: String, method: String, uri: String): String {
        if (challenge.trim().startsWith("Basic", ignoreCase = true)) {
            return "Basic " + Base64.encodeToString("${p.user}:${p.pass}".toByteArray(), Base64.NO_WRAP)
        }
        val a = parseParams(challenge.trim().substringAfter(' '))
        val realm = a["realm"] ?: ""
        val nonce = a["nonce"] ?: ""
        val qop = a["qop"]?.split(",")?.map { it.trim() }?.firstOrNull { it == "auth" }
        val ha1 = md5("${p.user}:$realm:${p.pass}")
        val ha2 = md5("$method:$uri")
        val nc = "00000001"
        val cnonce = hex(ByteArray(8).also { SecureRandom().nextBytes(it) })
        val resp = if (qop != null) md5("$ha1:$nonce:$nc:$cnonce:$qop:$ha2") else md5("$ha1:$nonce:$ha2")
        val sb = StringBuilder()
        sb.append("Digest username=\"${p.user}\", realm=\"$realm\", nonce=\"$nonce\", uri=\"$uri\", response=\"$resp\"")
        if (qop != null) sb.append(", qop=$qop, nc=$nc, cnonce=\"$cnonce\"")
        a["opaque"]?.let { sb.append(", opaque=\"$it\"") }
        a["algorithm"]?.let { sb.append(", algorithm=$it") }
        return sb.toString()
    }

    private fun open(method: String, path: String, auth: String?, readTimeout: Int): HttpURLConnection {
        val c = URL(base + path).openConnection() as HttpURLConnection
        c.requestMethod = method
        c.connectTimeout = 6000
        c.readTimeout = readTimeout
        c.useCaches = false
        c.instanceFollowRedirects = false
        if (auth != null) c.setRequestProperty("Authorization", auth)
        return c
    }

    private fun send(c: HttpURLConnection, body: ByteArray?) {
        if (body == null) return
        c.doOutput = true
        c.setRequestProperty("Content-Type", "application/xml; charset=UTF-8")
        c.setFixedLengthStreamingMode(body.size)
        c.outputStream.use { it.write(body) }
    }

    fun connect(method: String, path: String, body: ByteArray? = null, readTimeout: Int = 10000): HttpURLConnection {
        var c = open(method, path, null, readTimeout)
        send(c, body)
        if (c.responseCode == 401) {
            val challenges = c.headerFields.entries
                .filter { it.key != null && it.key.equals("WWW-Authenticate", ignoreCase = true) }
                .flatMap { it.value }
            val ch = challenges.firstOrNull { it.trim().startsWith("Digest", true) } ?: challenges.firstOrNull() ?: ""
            try { c.errorStream?.close() } catch (_: Exception) {}
            c.disconnect()
            c = open(method, path, authHeader(ch, method, path), readTimeout)
            send(c, body)
        }
        val code = c.responseCode
        if (code !in 200..299) {
            c.disconnect()
            throw IOException(if (code == 401) "Username ya password ghalat" else "HTTP $code")
        }
        return c
    }

    fun getText(path: String): String {
        val c = connect("GET", path)
        try { return c.inputStream.bufferedReader().readText() } finally { c.disconnect() }
    }

    fun getBytes(path: String): ByteArray {
        val c = connect("GET", path, null, 15000)
        try { return c.inputStream.readBytes() } finally { c.disconnect() }
    }

    fun putText(path: String, xml: String): String {
        val c = connect("PUT", path, xml.toByteArray(Charsets.UTF_8))
        try { return c.inputStream.bufferedReader().readText() } finally { c.disconnect() }
    }

    /** IP cameras added to the NVR (D1, D2, ...). */
    fun channels(): List<Channel> {
        val x = getText("/ISAPI/ContentMgmt/InputProxy/channels")
        return blocks(x, "InputProxyChannel").mapNotNull { b ->
            val id = tag(b, "id")?.toIntOrNull() ?: return@mapNotNull null
            Channel(id, tag(b, "name")?.ifBlank { null } ?: "Camera $id", tag(b, "ipAddress") ?: "")
        }.sortedBy { it.id }
    }

    /** channel id -> online */
    fun status(): Map<Int, Boolean> {
        val x = getText("/ISAPI/ContentMgmt/InputProxy/channels/status")
        val m = HashMap<Int, Boolean>()
        blocks(x, "InputProxyChannelStatus").forEach { b ->
            val id = tag(b, "id")?.toIntOrNull() ?: return@forEach
            m[id] = tag(b, "online").equals("true", ignoreCase = true)
        }
        return m
    }

    fun snapshot(ch: Int): ByteArray = getBytes("/ISAPI/Streaming/channels/${ch * 100 + 1}/picture")

    fun rename(ch: Int, name: String) {
        val path = "/ISAPI/ContentMgmt/InputProxy/channels/$ch"
        val x = getText(path)
        val esc = name.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        val nx = Regex("<name>[^<]*</name>").replaceFirst(x, Regex.escapeReplacement("<name>$esc</name>"))
        putText(path, nx)
    }

    /**
     * Reads the NVR event stream until it closes or [running] turns false.
     * [onEvent] gets the channel ids found in the event, the event type and whether it is active.
     */
    fun alertStream(running: () -> Boolean, onEvent: (List<Int>, String, Boolean) -> Unit) {
        val c = connect("GET", "/ISAPI/Event/notification/alertStream", null, 90000)
        try {
            val r = c.inputStream.bufferedReader()
            val sb = StringBuilder()
            var inside = false
            while (running()) {
                val line = r.readLine() ?: break
                if (line.contains("<EventNotificationAlert")) {
                    inside = true
                    sb.setLength(0)
                }
                if (inside) sb.append(line).append('\n')
                if (inside && line.contains("</EventNotificationAlert>")) {
                    inside = false
                    val x = sb.toString()
                    val ids = listOfNotNull(
                        tag(x, "dynChannelID")?.toIntOrNull(),
                        tag(x, "channelID")?.toIntOrNull()
                    )
                    onEvent(ids, tag(x, "eventType") ?: "", tag(x, "eventState").equals("active", true))
                }
            }
        } finally {
            c.disconnect()
        }
    }

    companion object {
        fun blocks(x: String, t: String): List<String> =
            Regex("<$t(?:\\s[^>]*)?>([\\s\\S]*?)</$t>").findAll(x).map { it.groupValues[1] }.toList()

        fun tag(x: String, t: String): String? =
            Regex("<$t(?:\\s[^>]*)?>([^<]*)</$t>").find(x)?.groupValues?.get(1)?.trim()
    }
}

/** Keeps the NVR event stream open in the background and reconnects when it drops. */
class AlertMonitor(private val api: Isapi, private val cb: (List<Int>, String) -> Unit) {
    @Volatile private var running = false
    private var t: Thread? = null

    fun start() {
        running = true
        t = Thread {
            while (running) {
                try {
                    api.alertStream({ running }) { ids, type, active -> if (active && running) cb(ids, type) }
                } catch (_: Exception) {
                }
                if (running) try { Thread.sleep(5000) } catch (_: InterruptedException) {}
            }
        }.apply { isDaemon = true; start() }
    }

    fun stop() {
        running = false
        t?.interrupt()
        t = null
    }
}
