package com.bwpexperts.cctvtv

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder
import java.security.SecureRandom

/**
 * Set up Telegram and WhatsApp from a phone: the TV shows a QR code, the phone (same Wi-Fi) opens a small
 * page served by the TV, fills the form and sends it back. Runs only while the QR window is open,
 * and only answers with the one-time key from the QR code.
 */
class PhoneSetup(private val ctx: Context, private val onSaved: (String) -> Unit) {

    private var server: ServerSocket? = null
    @Volatile private var running = false
    val key: String = (1..10).map { "abcdefghjkmnpqrstuvwxyz23456789"[SecureRandom().nextInt(31)] }.joinToString("")
    var url = ""
        private set

    fun start(): String? {
        val ip = lanIp() ?: return null
        val ss = try { ServerSocket(8790) } catch (_: Exception) { try { ServerSocket(0) } catch (_: Exception) { return null } }
        server = ss
        running = true
        url = "http://$ip:${ss.localPort}/s/$key"
        Thread {
            while (running) {
                val s = try { ss.accept() } catch (_: Exception) { break }
                Thread { try { handle(s) } catch (_: Exception) {} finally { try { s.close() } catch (_: Exception) {} } }.start()
            }
        }.apply { isDaemon = true; start() }
        return url
    }

    fun stop() {
        running = false
        try { server?.close() } catch (_: Exception) {}
        server = null
    }

    private fun handle(s: Socket) {
        s.soTimeout = 15000
        val inp = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
        val first = inp.readLine() ?: return
        val parts = first.split(' ')
        if (parts.size < 2) return
        val method = parts[0]; val path = parts[1].substringBefore('?')
        var len = 0
        while (true) {
            val l = inp.readLine() ?: break
            if (l.isEmpty()) break
            if (l.lowercase().startsWith("content-length:")) len = l.substringAfter(':').trim().toIntOrNull() ?: 0
        }
        if (path != "/s/$key") { send(s, 404, "<h3>This setup link has expired. Open the QR code on the TV again.</h3>"); return }
        if (method == "POST") {
            val buf = CharArray(len.coerceIn(0, 20000))
            var got = 0
            while (got < buf.size) { val n = inp.read(buf, got, buf.size - got); if (n < 0) break; got += n }
            val form = String(buf, 0, got).split('&').filter { it.contains('=') }.associate {
                URLDecoder.decode(it.substringBefore('='), "UTF-8") to URLDecoder.decode(it.substringAfter('='), "UTF-8").trim()
            }
            val msg = save(form)
            send(s, 200, page("<div class=ok>✅ Saved on the TV.<br>$msg</div><p>You can close this page.</p>"))
            onSaved(msg)
        } else {
            send(s, 200, page(formHtml()))
        }
    }

    private fun save(f: Map<String, String>): String {
        val a = Store.app(ctx)
        val r = RadarConfig(ctx)
        f["tgToken"]?.let { a.tgToken = it }
        f["tgChat"]?.let { a.tgChat = it }
        f["tgRelay"]?.let { a.tgRelay = it }
        a.tgOn = a.tgToken.isNotBlank() && a.tgChat.isNotBlank()
        Store.saveApp(ctx, a)
        f["waUrl"]?.let { r.waUrl = it }
        f["waKey"]?.let { r.waKey = it }
        f["waNum"]?.let { r.waNumbers = it }
        return "Telegram: " + (if (a.tgOn) "ON" else "off") +
            " · WhatsApp: " + (if (r.waReady) "ON for ${Radar.numbers(r.waNumbers).size} number(s)" else "off")
    }

    private fun esc(v: String) = v.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;")

    private fun formHtml(): String {
        val a = Store.app(ctx)
        val r = RadarConfig(ctx)
        fun field(name: String, label: String, value: String, hint: String, tip: String = "") =
            "<label>$label</label><input name=$name value=\"${esc(value)}\" placeholder=\"${esc(hint)}\" autocomplete=off>" +
                (if (tip.isNotEmpty()) "<small>$tip</small>" else "")
        return "<h1>Home CCTV · setup</h1><form method=post>" +
            "<h2>Telegram</h2>" +
            field("tgToken", "Bot token", a.tgToken, "123456789:AA…", "From @BotFather in Telegram.") +
            field("tgChat", "Chat ID(s)", a.tgChat, "9290474633, 123456789", "Comma between several family members. Get yours from @userinfobot.") +
            field("tgRelay", "Relay address (Pakistan)", a.tgRelay, "https://tg.bwpexperts.com/wp-json/hcctv/v1/tg", "Leave empty to use Telegram directly.") +
            "<h2>WhatsApp</h2>" +
            field("waUrl", "Bot portal alert address", r.waUrl, "https://…", "From your WhatsApp bot portal.") +
            field("waKey", "Portal API key", r.waKey, "") +
            field("waNum", "WhatsApp numbers", r.waNumbers, "923001234567, 923331234567", "With country code, comma between.") +
            "<button>Save on the TV</button></form>"
    }

    private fun page(body: String) = "<!doctype html><html><head><meta charset=utf-8>" +
        "<meta name=viewport content='width=device-width,initial-scale=1'><title>Home CCTV setup</title><style>" +
        "body{font-family:system-ui,sans-serif;background:#0b1220;color:#e8edf3;margin:0;padding:18px;max-width:560px}" +
        "h1{font-size:22px}h2{font-size:17px;margin:22px 0 6px;color:#3b9cff}label{display:block;margin:12px 0 4px;font-weight:600}" +
        "input{width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #2a3648;background:#141b25;color:#fff;font-size:16px}" +
        "small{color:#9aa6b5}button{margin-top:22px;width:100%;padding:14px;border:0;border-radius:10px;background:#3b9cff;color:#fff;font-size:17px;font-weight:700}" +
        ".ok{background:#123524;border:1px solid #22c55e;padding:16px;border-radius:10px;font-size:17px}</style></head><body>$body</body></html>"

    private fun send(s: Socket, code: Int, html: String) {
        val b = html.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $code ${if (code == 200) "OK" else "Not Found"}\r\nContent-Type: text/html; charset=utf-8\r\n" +
            "Content-Length: ${b.size}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        s.getOutputStream().apply { write(head.toByteArray()); write(b); flush() }
    }

    companion object {
        fun lanIp(): String? = try {
            NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && !it.isLoopback }
                .flatMap { it.inetAddresses.toList() }
                .filterIsInstance<Inet4Address>()
                .firstOrNull { it.isSiteLocalAddress }?.hostAddress
        } catch (_: Exception) { null }

        fun qr(text: String, size: Int = 520): Bitmap {
            val m = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size, mapOf(EncodeHintType.MARGIN to 1))
            val px = IntArray(size * size) { i -> if (m[i % size, i / size]) Color.BLACK else Color.WHITE }
            return Bitmap.createBitmap(px, size, size, Bitmap.Config.ARGB_8888)
        }
    }
}
