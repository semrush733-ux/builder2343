package com.bwpexperts.botportal

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.webkit.CookieManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/** Looks at the portal every 15 minutes (the shortest time Android allows) with the sign-in of this app. */
object Alerts {
    const val CHANNEL = "work"

    fun start(c: Context) {
        if (Build.VERSION.SDK_INT >= 26) c.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(CHANNEL, c.getString(R.string.channel), NotificationManager.IMPORTANCE_HIGH))
        val job = PeriodicWorkRequestBuilder<Look>(15, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()
        WorkManager.getInstance(c).enqueueUniquePeriodicWork("look", ExistingPeriodicWorkPolicy.KEEP, job)
    }
}

class Look(c: Context, p: WorkerParameters) : Worker(c, p) {
    override fun doWork(): Result {
        try {
            val s = status() ?: return Result.success()
            val seen = applicationContext.getSharedPreferences("seen", Context.MODE_PRIVATE)

            val sales = s.optJSONArray("sales")
            val ids = (0 until (sales?.length() ?: 0)).map { sales!!.getJSONObject(it) }.filter { it.optString("status") == "new" }.map { it.optLong("id") }
            val last = seen.getLong("pay", 0)
            if (ids.any { it > last }) say(1, if (ids.size == 1) text(R.string.n_pay) else text(R.string.n_pays, ids.size), text(R.string.n_pay_text), "home")
            else if (ids.isEmpty()) clear(1)

            val books = s.optInt("bookWait")
            if (books > seen.getInt("book", 0)) say(2, if (books == 1) text(R.string.n_book) else text(R.string.n_books, books), text(R.string.n_book_text), "bookings")
            else if (books == 0) clear(2)

            // Two looks in a row, so that a short break of the line is not reported.
            val list = s.optJSONObject("whatsapp")?.optJSONArray("list")
            val down = s.optBoolean("on") && list != null && list.length() > 0 && (0 until list.length()).none { list.getJSONObject(it).optString("state") == "open" }
            val times = if (down) seen.getInt("down", 0) + 1 else 0
            if (times == 2) say(3, text(R.string.n_wa), text(R.string.n_wa_text), "home") else if (times == 0) clear(3)

            seen.edit().putLong("pay", maxOf(last, ids.maxOrNull() ?: 0L)).putInt("book", books).putInt("down", times).apply()
        } catch (e: Exception) {
            // No line now: the next look tells.
        }
        return Result.success()
    }

    /** Null when nobody is signed in. */
    private fun status(): JSONObject? {
        val cookies = CookieManager.getInstance().getCookie(BuildConfig.SITE) ?: return null
        if (!cookies.contains("sid=")) return null
        val line = URL(BuildConfig.SITE + "/api/status").openConnection() as HttpURLConnection
        try {
            line.connectTimeout = 15000
            line.readTimeout = 15000
            line.instanceFollowRedirects = false
            line.setRequestProperty("Cookie", cookies)
            return if (line.responseCode == 200) JSONObject(line.inputStream.bufferedReader().readText()) else null
        } finally {
            line.disconnect()
        }
    }

    private fun text(id: Int, vararg a: Any) = applicationContext.getString(id, *a)
    private fun clear(id: Int) = NotificationManagerCompat.from(applicationContext).cancel(id)

    private fun say(id: Int, title: String, body: String, tab: String) {
        val c = applicationContext
        if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val go = Intent(c, MainActivity::class.java).putExtra("tab", tab).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val open = PendingIntent.getActivity(c, id, go, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(c, Alerts.CHANNEL).setSmallIcon(R.drawable.ic_alert).setColor(c.getColor(R.color.accent))
            .setContentTitle(title).setContentText(body).setContentIntent(open).setAutoCancel(true).setPriority(NotificationCompat.PRIORITY_HIGH).build()
        NotificationManagerCompat.from(c).notify(id, n)
    }
}
