package com.bwpexperts.cctvalarm

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import org.json.JSONArray
import org.json.JSONObject

/** Saved settings of the phone alarm app. */
object Prefs {
    private fun sp(c: Context) = c.getSharedPreferences("alarm", Context.MODE_PRIVATE)
    fun code(c: Context) = sp(c).getString("code", "") ?: ""
    fun server(c: Context) = (sp(c).getString("server", "") ?: "").ifBlank { "https://ntfy.sh" }
    fun seconds(c: Context) = sp(c).getInt("sec", 60)
    fun save(c: Context, code: String, server: String) =
        sp(c).edit().putString("code", normalize(code)).putString("server", server.trim().trimEnd('/')).apply()
    fun setSeconds(c: Context, s: Int) = sp(c).edit().putInt("sec", s).apply()
    fun lastId(c: Context) = sp(c).getString("lastId", "") ?: ""
    fun setLastId(c: Context, id: String) = sp(c).edit().putString("lastId", id).apply()

    fun normalize(code: String) = code.lowercase().filter { it.isLetterOrDigit() }
    fun topic(c: Context) = "hcctv-" + code(c)

    /** Last alarms (newest first) for the list on the main screen. */
    fun history(c: Context): List<Pair<Long, String>> {
        val a = try { JSONArray(sp(c).getString("hist", "[]")) } catch (_: Exception) { JSONArray() }
        return (0 until a.length()).map { a.getJSONObject(it) }.map { it.optLong("t") to it.optString("m") }
    }

    fun addHistory(c: Context, msg: String) {
        val l = history(c).toMutableList()
        l.add(0, System.currentTimeMillis() to msg)
        val a = JSONArray()
        l.take(20).forEach { a.put(JSONObject().put("t", it.first).put("m", it.second)) }
        sp(c).edit().putString("hist", a.toString()).apply()
    }
}

/** Loud alarm sound on the ALARM stream: it rings even when the phone is on silent / vibrate. */
object Alarm {
    const val CH_ALARM = "alarm2"
    const val CH_SERVICE = "listen"
    const val NOTIF_ALARM = 2

    private var player: MediaPlayer? = null
    private var tone: ToneGenerator? = null
    private var oldVolume = -1
    private var wake: PowerManager.WakeLock? = null
    private val h = Handler(Looper.getMainLooper())
    private val stopper = Runnable { stopAppOnly() }
    private var appCtx: Context? = null
    @Volatile var ringing = false
        private set
    var lastText = ""

    fun channels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = c.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH_SERVICE, "Listening for alarms", NotificationManager.IMPORTANCE_MIN).apply {
            setShowBadge(false)
        })
        nm.createNotificationChannel(NotificationChannel(CH_ALARM, "Camera alarm", NotificationManager.IMPORTANCE_HIGH).apply {
            setBypassDnd(true)
            setSound(null, null)          // the app plays the sound itself on the alarm stream
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
    }

    fun start(c: Context, text: String) {
        val ctx = c.applicationContext
        appCtx = ctx
        lastText = text
        Prefs.addHistory(ctx, text)
        h.post {
            stopSound()
            ringing = true
            val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "cctvalarm:ring").apply {
                acquire(Prefs.seconds(ctx) * 1000L + 5000)
            }
            // alarm volume to the top while ringing
            val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            try {
                oldVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
            } catch (_: Exception) { oldVolume = -1 }
            try {
                val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                player = MediaPlayer().apply {
                    setAudioAttributes(AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    setDataSource(ctx, uri)
                    isLooping = true
                    prepare()
                    start()
                }
            } catch (_: Exception) {
                player = null
                try {
                    tone = ToneGenerator(AudioManager.STREAM_ALARM, 100).apply {
                        startTone(ToneGenerator.TONE_CDMA_EMERGENCY_RINGBACK, Prefs.seconds(ctx) * 1000)
                    }
                } catch (_: Exception) {}
            }
            vibrate(ctx)
            showNotification(ctx, text)
            h.removeCallbacks(stopper)
            h.postDelayed(stopper, Prefs.seconds(ctx) * 1000L)
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrate(c: Context) {
        val v = c.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
        val pattern = longArrayOf(0, 800, 400)
        try {
            if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createWaveform(pattern, 0),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            else v.vibrate(pattern, 0)
        } catch (_: Exception) {}
    }

    private fun showNotification(c: Context, text: String) {
        val open = PendingIntent.getActivity(c, 1, Intent(c, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(c, 2, Intent(c, ListenService::class.java).setAction(ListenService.ACTION_STOP_ALARM),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CH_ALARM) else Notification.Builder(c).setPriority(Notification.PRIORITY_MAX)
        val n = b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("🚨 CCTV alarm")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setFullScreenIntent(open, true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(c, android.R.drawable.ic_lock_idle_alarm), "STOP ALARM", stop).build())
            .setOngoing(true)
            .build()
        c.getSystemService(NotificationManager::class.java).notify(NOTIF_ALARM, n)
        // when the screen is on and the app is allowed, show the big red screen at once
        try { c.startActivity(Intent(c, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) {}
    }

    private fun stopSound() {
        try { player?.stop() } catch (_: Exception) {}
        try { player?.release() } catch (_: Exception) {}
        player = null
        try { tone?.stopTone(); tone?.release() } catch (_: Exception) {}
        tone = null
        val c = appCtx ?: return
        try { (c.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)?.cancel() } catch (_: Exception) {}
        if (oldVolume >= 0) {
            try { (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).setStreamVolume(AudioManager.STREAM_ALARM, oldVolume, 0) } catch (_: Exception) {}
            oldVolume = -1
        }
        try { if (wake?.isHeld == true) wake?.release() } catch (_: Exception) {}
        wake = null
    }

    private fun stopAppOnly() {
        h.removeCallbacks(stopper)
        stopSound()
        ringing = false
        appCtx?.getSystemService(NotificationManager::class.java)?.cancel(NOTIF_ALARM)
        AlarmActivity.closeIfOpen()
    }

    fun stop() = h.post { stopAppOnly() }
}
