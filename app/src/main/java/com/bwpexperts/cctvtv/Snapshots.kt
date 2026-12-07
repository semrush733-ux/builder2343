package com.bwpexperts.cctvtv

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

object Snapshots {
    /** Saves in the app's picture folder (for sharing) and, on Android 10+, in the gallery too. */
    fun save(c: Context, bytes: ByteArray, tag: String): File {
        val name = "HomeCCTV_${tag}_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date()) + ".jpg"
        val dir = File(c.getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: c.filesDir, "snapshots")
        dir.mkdirs()
        val f = File(dir, name)
        f.writeBytes(bytes)
        if (Build.VERSION.SDK_INT >= 29) {
            try {
                val v = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/HomeCCTV")
                }
                c.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v)?.let { u ->
                    c.contentResolver.openOutputStream(u)?.use { it.write(bytes) }
                }
            } catch (_: Exception) {
            }
        }
        return f
    }
}
