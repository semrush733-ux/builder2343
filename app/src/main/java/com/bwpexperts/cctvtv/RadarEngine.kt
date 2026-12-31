package com.bwpexperts.cctvtv

import android.content.Context
import android.graphics.RectF
import android.os.Handler

/**
 * Watches the radar zones: during the radar hours it takes a picture of every camera that has a zone
 * about once a second, looks for people, and reports when a person is inside a zone.
 * Also asks the WhatsApp bot portal for commands such as "radar off".
 */
class RadarEngine(
    private val ctx: Context,
    private val profile: NvrProfile,
    private val api: Isapi,
    private val main: Handler,
    private val onHit: (zone: RadarZone, jpeg: ByteArray, people: List<RectF>) -> Unit,
    private val onWaCommand: (from: String, text: String) -> Unit,
) {
    @Volatile private var running = false
    private var t: Thread? = null
    private var w: Thread? = null
    private var det: Detector? = null
    private val streak = HashMap<Int, Int>()          // zone index -> pictures in a row with a person inside
    private val lastHit = HashMap<Int, Long>()        // zone index -> last alert time
    @Volatile var lastCheck = 0L                       // for the status text
    @Volatile var detectorOk = true

    fun start() {
        if (running) return
        running = true
        t = Thread {
            while (running) {
                val cfg = RadarConfig(ctx)
                val zones = cfg.zones(profile.id)
                if (zones.isEmpty() || !cfg.active()) { nap(15000); continue }
                val d = det ?: Detector(ctx).also { det = it }
                if (!d.available) { detectorOk = false; nap(60000); continue }
                detectorOk = true
                val started = System.currentTimeMillis()
                for (cam in zones.map { it.cam }.distinct()) {
                    if (!running) break
                    val jpeg = try { api.snapshot(profile.ch(cam)) } catch (_: Exception) { null } ?: continue
                    val people = d.people(jpeg) ?: continue
                    lastCheck = System.currentTimeMillis()
                    zones.withIndex().filter { it.value.cam == cam }.forEach { (zi, z) ->
                        val inside = people.filter { z.hits(it) }
                        if (inside.isEmpty()) { streak[zi] = 0; return@forEach }
                        val n = (streak[zi] ?: 0) + 1
                        streak[zi] = n
                        // "stays 2 seconds" = seen in 2 pictures in a row
                        val need = if (cfg.dwellSec >= 2) 2 else 1
                        val now = System.currentTimeMillis()
                        if (n >= need && now - (lastHit[zi] ?: 0L) >= cfg.cooldownSec * 1000L) {
                            lastHit[zi] = now
                            main.post { onHit(z, jpeg, inside) }
                        }
                    }
                }
                // about one round per second
                val spent = System.currentTimeMillis() - started
                if (spent < 1000) nap(1000 - spent)
            }
            det?.close()
            det = null
        }.apply { isDaemon = true; name = "radar"; start() }

        w = Thread {
            while (running) {
                val cfg = RadarConfig(ctx)
                if (cfg.waUrl.isNotBlank()) {
                    try {
                        for ((from, text) in Radar.waPoll(cfg)) main.post { onWaCommand(from, text) }
                    } catch (_: Exception) {}
                    nap(15000)
                } else nap(60000)
            }
        }.apply { isDaemon = true; name = "wa-poll"; start() }
    }

    private fun nap(ms: Long) {
        try { Thread.sleep(ms) } catch (_: InterruptedException) {}
    }

    fun stop() {
        running = false
        t?.interrupt(); w?.interrupt()
        t = null; w = null
    }
}
