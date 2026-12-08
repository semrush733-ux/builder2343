package com.bwpexperts.cctvtv

import java.io.IOException

/**
 * PTZ through the NVR, and image / light settings straight on the camera (Hikvision ISAPI).
 * All calls block: run them on a background thread.
 */
class CameraControl(private val nvr: NvrProfile, private val cam: Int) {

    private val nvrApi = Isapi(nvr)

    // ---------------- PTZ (through the NVR)

    /** pan / tilt / zoom speed -100..100; all zero = stop. */
    fun ptz(pan: Int, tilt: Int, zoom: Int) {
        val xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><PTZData>" +
            "<pan>$pan</pan><tilt>$tilt</tilt><zoom>$zoom</zoom></PTZData>"
        nvrApi.putText("/ISAPI/ContentMgmt/PTZCtrlProxy/channels/${nvr.ch(cam)}/continuous", xml)
    }

    // ---------------- image settings (on the camera itself)

    private fun camApi(): Isapi {
        val p = nvr.cameraProfile(cam) ?: throw IOException("Camera IP unknown. Settings › Load cameras from the NVR.")
        return Isapi(p)
    }

    private fun replaceTag(xml: String, tag: String, value: String): String {
        val r = Regex("<$tag>[^<]*</$tag>")
        if (!r.containsMatchIn(xml)) throw IOException("This camera does not support $tag")
        return r.replaceFirst(xml, Regex.escapeReplacement("<$tag>$value</$tag>"))
    }

    /** mode: auto, day (colour), night (black & white) */
    fun setDayNight(mode: String) {
        val api = camApi()
        val path = "/ISAPI/Image/channels/1/IrcutFilter"
        val x = api.getText(path)
        api.putText(path, replaceTag(x, "IrcutFilterType", mode))
    }

    fun dayNight(): String? = try {
        Isapi.tag(camApi().getText("/ISAPI/Image/channels/1/IrcutFilter"), "IrcutFilterType")
    } catch (_: Exception) { null }

    /**
     * Supplement light. Values the camera may accept:
     * colorVuWhiteLight (white light), irLight (infrared), eventIntelligence (smart), close (off)
     */
    fun setLight(mode: String) {
        val api = camApi()
        val path = "/ISAPI/Image/channels/1/supplementLight"
        val x = api.getText(path)
        api.putText(path, replaceTag(x, "supplementLightMode", mode))
    }

    fun light(): String? = try {
        Isapi.tag(camApi().getText("/ISAPI/Image/channels/1/supplementLight"), "supplementLightMode")
    } catch (_: Exception) { null }

    data class Colour(val brightness: Int, val contrast: Int, val saturation: Int)

    fun colour(): Colour {
        val x = camApi().getText("/ISAPI/Image/channels/1/color")
        return Colour(
            Isapi.tag(x, "brightnessLevel")?.toIntOrNull() ?: 50,
            Isapi.tag(x, "contrastLevel")?.toIntOrNull() ?: 50,
            Isapi.tag(x, "saturationLevel")?.toIntOrNull() ?: 50
        )
    }

    /** Adds [delta] to brightness / contrast / saturation ("brightnessLevel" etc.), 0..100. */
    fun changeColour(tag: String, delta: Int): Int {
        val api = camApi()
        val path = "/ISAPI/Image/channels/1/color"
        val x = api.getText(path)
        val now = Isapi.tag(x, tag)?.toIntOrNull() ?: 50
        val v = (now + delta).coerceIn(0, 100)
        api.putText(path, replaceTag(x, tag, v.toString()))
        return v
    }
}
