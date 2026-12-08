package com.bwpexperts.cctvtv

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Saves / restores every setting: NVRs, app settings, layouts, presets, Telegram. */
object Backup {

    private fun prefNames(c: Context): List<String> {
        val names = arrayListOf("store")
        Store.profiles(c).forEach { names.add("layout_${it.id}") }
        return names
    }

    fun export(c: Context): String {
        val root = JSONObject().put("app", "HomeCCTV").put("version", 1).put("created", System.currentTimeMillis())
        val prefs = JSONObject()
        for (n in prefNames(c)) {
            val all = c.getSharedPreferences(n, Context.MODE_PRIVATE).all
            val o = JSONObject()
            for ((k, v) in all) {
                val e = JSONObject()
                when (v) {
                    is Boolean -> e.put("t", "b").put("v", v)
                    is Int -> e.put("t", "i").put("v", v)
                    is Long -> e.put("t", "l").put("v", v)
                    is Float -> e.put("t", "f").put("v", v.toDouble())
                    is String -> e.put("t", "s").put("v", v)
                    is Set<*> -> e.put("t", "ss").put("v", JSONArray(v.map { it.toString() }))
                    else -> continue
                }
                o.put(k, e)
            }
            prefs.put(n, o)
        }
        root.put("prefs", prefs)
        return root.toString(2)
    }

    /** Returns false when the text is not a Home CCTV backup. */
    fun restore(c: Context, text: String): Boolean {
        val root = try { JSONObject(text) } catch (_: Exception) { return false }
        if (root.optString("app") != "HomeCCTV") return false
        val prefs = root.optJSONObject("prefs") ?: return false
        for (n in prefs.keys()) {
            if (n != "store" && !n.startsWith("layout_")) continue
            val o = prefs.getJSONObject(n)
            val ed = c.getSharedPreferences(n, Context.MODE_PRIVATE).edit().clear()
            for (k in o.keys()) {
                val e = o.getJSONObject(k)
                when (e.optString("t")) {
                    "b" -> ed.putBoolean(k, e.getBoolean("v"))
                    "i" -> ed.putInt(k, e.getInt("v"))
                    "l" -> ed.putLong(k, e.getLong("v"))
                    "f" -> ed.putFloat(k, e.getDouble("v").toFloat())
                    "s" -> ed.putString(k, e.getString("v"))
                    "ss" -> {
                        val a = e.getJSONArray("v")
                        ed.putStringSet(k, (0 until a.length()).map { a.getString(it) }.toSet())
                    }
                }
            }
            ed.commit()
        }
        return true
    }

    fun fileName() = "HomeCCTV-backup-" + SimpleDateFormat("yyyyMMdd-HHmm", Locale.US).format(Date()) + ".json"

    /** Writes the backup to the app folder and, on Android 10+, to Downloads. */
    fun saveFile(c: Context): File {
        val text = export(c)
        val name = fileName()
        val dir = File(c.getExternalFilesDir(null) ?: c.filesDir, "backup")
        dir.mkdirs()
        val f = File(dir, name)
        f.writeText(text)
        if (Build.VERSION.SDK_INT >= 29) {
            try {
                val v = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                }
                c.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)?.let { u ->
                    c.contentResolver.openOutputStream(u)?.use { it.write(text.toByteArray()) }
                }
            } catch (_: Exception) {
            }
        }
        return f
    }

    /** Newest backup the app saved itself (used when the TV has no file picker). */
    fun latestLocal(c: Context): File? {
        val dir = File(c.getExternalFilesDir(null) ?: c.filesDir, "backup")
        return dir.listFiles()?.filter { it.name.endsWith(".json") }?.maxByOrNull { it.lastModified() }
    }
}
