package com.bwpexperts.cctvalarm

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * Keeps one connection open to the push server (ntfy) on the pairing topic.
 * When the TV sends a radar alarm, the phone rings.
 */
class ListenService : Service() {

    companion object {
        const val ACTION_STOP_ALARM = "stop_alarm"
        @Volatile var connected = false
        @Volatile var lastError = ""

        fun start(c: Context) {
            if (Prefs.code(c).isBlank()) return
            val i = Intent(c, ListenService::class.java)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        }

        fun restart(c: Context) {
            c.stopService(Intent(c, ListenService::class.java))
            start(c)
        }
    }

    @Volatile private var running = false
    private var t: Thread? = null
    private var call: okhttp3.Call? = null

    private val http = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(100, TimeUnit.SECONDS)      // the server sends a keep-alive every ~45 s
        .retryOnConnectionFailure(true)
        .build()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Alarm.channels(this)
        if (intent?.action == ACTION_STOP_ALARM) {
            Alarm.stop()
        }
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, Alarm.CH_SERVICE) else Notification.Builder(this)
        val n = b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("CCTV Alarm is on")
            .setContentText("Waiting for alarms from the TV")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(1, n)
        if (!running) listen()
        return START_STICKY
    }

    private fun listen() {
        running = true
        t = Thread {
            var wait = 3000L
            while (running) {
                val code = Prefs.code(this)
                if (code.isBlank()) { connected = false; nap(10000); continue }
                val since = Prefs.lastId(this)
                val url = Prefs.server(this) + "/" + Prefs.topic(this) + "/json" + (if (since.isNotBlank()) "?since=$since" else "")
                try {
                    val c = http.newCall(Request.Builder().url(url).build())
                    call = c
                    c.execute().use { r ->
                        if (!r.isSuccessful) throw Exception("server HTTP ${r.code}")
                        connected = true
                        lastError = ""
                        wait = 3000L
                        val src = r.body?.source() ?: throw Exception("no data")
                        while (running) {
                            val line = src.readUtf8Line() ?: break
                            if (line.isBlank()) continue
                            val o = try { JSONObject(line) } catch (_: Exception) { continue }
                            if (o.optString("event") != "message") continue
                            val id = o.optString("id")
                            if (id.isNotBlank()) Prefs.setLastId(this, id)
                            // missed while offline for a long time: don't ring for old news
                            val age = System.currentTimeMillis() / 1000 - o.optLong("time", 0)
                            val text = listOf(o.optString("title"), o.optString("message")).filter { it.isNotBlank() }.joinToString("\n")
                            if (age > 180) { Prefs.addHistory(this, "(missed) $text"); continue }
                            Alarm.start(this, text.ifBlank { "Person detected" })
                        }
                    }
                } catch (e: Exception) {
                    lastError = e.message ?: e.javaClass.simpleName
                }
                connected = false
                if (running) { nap(wait); wait = (wait * 2).coerceAtMost(60000L) }
            }
        }.apply { isDaemon = true; start() }
    }

    private fun nap(ms: Long) {
        try { Thread.sleep(ms) } catch (_: InterruptedException) {}
    }

    override fun onDestroy() {
        running = false
        connected = false
        try { call?.cancel() } catch (_: Exception) {}
        t?.interrupt()
        super.onDestroy()
    }
}

class BootReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        try { ListenService.start(c) } catch (_: Exception) {}
    }
}
