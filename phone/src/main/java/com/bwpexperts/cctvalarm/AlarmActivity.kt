package com.bwpexperts.cctvalarm

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/** Big red screen while the alarm rings (also over the lock screen). */
class AlarmActivity : Activity() {

    companion object {
        private var current: WeakReference<AlarmActivity>? = null
        fun closeIfOpen() { current?.get()?.finish() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        current = WeakReference(this)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        @Suppress("DEPRECATION")
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.rgb(185, 28, 28))
            setPadding(48, 48, 48, 48)
        }
        box.addView(TextView(this).apply {
            text = "🚨"
            textSize = 72f
            gravity = Gravity.CENTER
        })
        box.addView(TextView(this).apply {
            text = "PERSON DETECTED"
            textSize = 30f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        })
        box.addView(TextView(this).apply {
            text = Alarm.lastText
            textSize = 18f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(0, 24, 0, 48)
        })
        box.addView(Button(this).apply {
            text = "STOP ALARM"
            textSize = 22f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.rgb(185, 28, 28))
            setBackgroundColor(Color.WHITE)
            setPadding(48, 36, 48, 36)
            setOnClickListener { Alarm.stop(); finish() }
        }, LinearLayout.LayoutParams(-1, -2))
        setContentView(box)
    }

    override fun onDestroy() {
        if (current?.get() === this) current = null
        super.onDestroy()
    }
}
