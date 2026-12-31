package com.bwpexperts.cctvtv

import android.content.Context
import android.os.Handler

/**
 * Listens for commands sent to the user's Telegram bot (/snap, /status, /away ...).
 * Only messages from the saved chat ID are accepted.
 */
class TelegramBot(
    private val ctx: Context,
    private val main: Handler,
    private val onCommand: (cmd: String, arg: String, chat: String) -> Unit,
    private val onBackupFile: (ByteArray) -> Unit,
    private val onVoice: (ByteArray, String) -> Unit
) {
    @Volatile private var running = false
    private var t: Thread? = null

    private fun prefs() = ctx.getSharedPreferences("store", Context.MODE_PRIVATE)

    fun start() {
        running = true
        t = Thread {
            while (running) {
                val a = Store.app(ctx)
                Telegram.configure(a)
                if (!a.telegramReady) {
                    sleep(30000)
                    continue
                }
                try {
                    var offset = prefs().getLong("tgOffset", 0L)
                    if (offset == 0L) {
                        // first start: skip old messages, only answer new ones
                        val last = Telegram.getUpdates(a.tgToken, -1, 0)
                        offset = if (last.length() > 0) last.getJSONObject(last.length() - 1).getLong("update_id") + 1 else 1L
                        prefs().edit().putLong("tgOffset", offset).apply()
                    }
                    val ups = Telegram.getUpdates(a.tgToken, offset, 25)
                    for (i in 0 until ups.length()) {
                        val u = ups.getJSONObject(i)
                        offset = maxOf(offset, u.getLong("update_id") + 1)
                        val allowed = Telegram.chats(a.tgChat)
                        // tapped button under an alert (Show on TV / New photo)
                        val cb = u.optJSONObject("callback_query")
                        if (cb != null) {
                            val cbChat = cb.optJSONObject("message")?.optJSONObject("chat")?.opt("id")?.toString()
                                ?: cb.optJSONObject("from")?.opt("id")?.toString() ?: continue
                            if (cbChat !in allowed) continue
                            val data = cb.optString("data")
                            Telegram.answerCallback(a.tgToken, cb.getString("id"), "OK")
                            val cmd = "/" + data.substringBefore(':')
                            val arg = data.substringAfter(':', "")
                            main.post { onCommand(cmd, arg, cbChat) }
                            continue
                        }
                        val msg = u.optJSONObject("message") ?: continue
                        val chat = msg.optJSONObject("chat")?.opt("id")?.toString() ?: continue
                        if (chat !in allowed) continue
                        val doc = msg.optJSONObject("document")
                        if (doc != null && doc.optString("file_name").startsWith("HomeCCTV-backup")) {
                            val bytes = Telegram.downloadFile(a.tgToken, doc.getString("file_id"))
                            main.post { onBackupFile(bytes) }
                            continue
                        }
                        // voice note / audio file: play it on the TV
                        val voice = msg.optJSONObject("voice") ?: msg.optJSONObject("audio")
                        if (voice != null) {
                            val bytes = Telegram.downloadFile(a.tgToken, voice.getString("file_id"))
                            val ext = if (msg.has("voice")) "ogg" else (voice.optString("file_name").substringAfterLast('.', "mp3"))
                            main.post { onVoice(bytes, ext) }
                            continue
                        }
                        var text = msg.optString("text").trim()
                        // keyboard buttons send their label as text
                        text = when (text) {
                            "📷 Snap all" -> "/snap"
                            "📺 All cameras on TV" -> "/grid"
                            "🔄 Tour" -> "/tour"
                            "📊 Status" -> "/status"
                            "🕘 Events" -> "/events"
                            "☀ Summary" -> "/summary"
                            "🔔 Away" -> "/away"
                            "🔕 Home" -> "/home"
                            "🌙 Auto" -> "/auto"
                            "🛰 Radar on" -> "/radar on"
                            "🛰 Radar off" -> "/radar off"
                            "🛰 Radar auto" -> "/radar auto"
                            "🔇 Siren off" -> "/siren off"
                            else -> text
                        }
                        if (!text.startsWith("/")) continue
                        val cmd = text.substringBefore(' ').substringBefore('@').lowercase()
                        val arg = text.substringAfter(' ', "").trim()
                        main.post { onCommand(cmd, arg, chat) }
                    }
                    prefs().edit().putLong("tgOffset", offset).apply()
                } catch (_: Exception) {
                    sleep(10000)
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
