package com.bwpexperts.cctvtv

import android.content.Context
import org.json.JSONObject

/**
 * Screen layout the user arranges on the TV (per NVR):
 *  order  - camera indexes in display order (drag-drop / move changes it)
 *  hidden - cameras not shown
 *  main   - camera shown big in "focus" layout
 *  focus  - true = one big camera + small ones, false = equal grid
 */
class ViewState(
    val order: MutableList<Int>,
    val hidden: MutableSet<Int>,
    var main: Int,
    var focus: Boolean,
    var split: Int = 0,                          // 0 = auto, else Hikvision style 1/4/6/8/9/16 boxes
    val slots: MutableList<Int> = mutableListOf() // camera per box (-1 = empty)
) {
    /** Box layouts like the NVR's own screen split. */
    fun applySplit(n: Int) {
        split = n
        if (n <= 0) return
        val vis = visible()
        val keep = slots.map { if (it in vis) it else -1 }.take(n).toMutableList()
        while (keep.size < n) keep.add(-1)
        // no camera twice
        val seen = HashSet<Int>()
        for (i in keep.indices) if (keep[i] >= 0 && !seen.add(keep[i])) keep[i] = -1
        val free = vis.filter { it !in seen }.iterator()
        for (i in keep.indices) if (keep[i] < 0 && free.hasNext()) keep[i] = free.next()
        slots.clear()
        slots.addAll(keep)
    }

    /** Put [cam] in box [slot]; if it was in another box the two boxes swap. */
    fun putInSlot(slot: Int, cam: Int) {
        if (slot !in slots.indices) return
        hidden.remove(cam)
        val j = slots.indexOf(cam)
        if (j >= 0) slots[j] = slots[slot]
        slots[slot] = cam
    }

    fun visible(): List<Int> = order.filter { it !in hidden }

    /** Display order. [forceMain] (motion alert) is shown big even in grid layout. */
    fun displayList(forceMain: Int = -1): List<Int> {
        val vis = visible()
        val useFocus = focus || forceMain in vis
        if (!useFocus || vis.size < 2) return vis
        val m = if (forceMain in vis) forceMain else (mainOrFirst() ?: return vis)
        return listOf(m) + vis.filter { it != m }
    }

    fun mainOrFirst(): Int? {
        val vis = visible()
        return if (main in vis) main else vis.firstOrNull()
    }

    /** Swap two cameras. In focus layout, swapping with the big one makes the other one big. */
    fun swap(a: Int, b: Int) {
        if (a == b) return
        if (split > 0) {
            val sa = slots.indexOf(a)
            val sb = slots.indexOf(b)
            if (sa >= 0 && sb >= 0) { slots[sa] = b; slots[sb] = a }
            return
        }
        val ia = order.indexOf(a)
        val ib = order.indexOf(b)
        if (ia < 0 || ib < 0) return
        order[ia] = b
        order[ib] = a
        if (focus) {
            val m = mainOrFirst()
            if (m == a) main = b else if (m == b) main = a
        }
    }

    fun hide(cam: Int) {
        hidden.add(cam)
        if (main == cam) main = -1
        val j = slots.indexOf(cam)
        if (j >= 0) slots[j] = -1
    }

    fun toJson(): JSONObject = JSONObject()
        .put("order", order.joinToString(","))
        .put("hidden", hidden.joinToString(","))
        .put("main", main)
        .put("focus", focus)
        .put("split", split)
        .put("slots", slots.joinToString(","))

    fun save(c: Context, pid: String) {
        prefs(c, pid).edit().putString("state", toJson().toString()).apply()
    }

    companion object {
        private fun prefs(c: Context, pid: String) = c.getSharedPreferences("layout_$pid", Context.MODE_PRIVATE)

        private fun ints(s: String?): List<Int> =
            s?.split(",")?.mapNotNull { it.trim().toIntOrNull() } ?: emptyList()

        private fun fromJson(o: JSONObject?, count: Int): ViewState {
            val valid = 0 until count
            val order = ints(o?.optString("order")).filter { it in valid }.distinct().toMutableList()
            for (i in valid) if (i !in order) order.add(i)
            val hidden = ints(o?.optString("hidden")).filter { it in valid }.toMutableSet()
            val main = (o?.optInt("main", 0) ?: 0).let { if (it in valid) it else -1 }
            val st = ViewState(order, hidden, main, o?.optBoolean("focus", false) ?: false)
            st.slots.addAll(ints(o?.optString("slots")).map { if (it in valid) it else -1 })
            val sp = o?.optInt("split", 0) ?: 0
            if (sp in listOf(1, 4, 6, 8, 9, 16)) st.applySplit(sp)
            return st
        }

        fun load(c: Context, pid: String, count: Int): ViewState {
            val raw = prefs(c, pid).getString("state", null)
            if (raw != null) return try { fromJson(JSONObject(raw), count) } catch (_: Exception) { fromJson(null, count) }
            // upgrade from v1.1 (one NVR, flat keys)
            val old = c.getSharedPreferences("layout", Context.MODE_PRIVATE)
            if (pid == "home" && old.contains("order")) {
                val o = JSONObject()
                    .put("order", old.getString("order", ""))
                    .put("hidden", old.getString("hidden", ""))
                    .put("main", old.getInt("main", 0))
                    .put("focus", old.getBoolean("focus", false))
                return fromJson(o, count)
            }
            return fromJson(null, count)
        }

        // ---------- presets (saved layouts like "Night", "Day")

        private fun presets(c: Context, pid: String): JSONObject =
            try { JSONObject(prefs(c, pid).getString("presets", "{}") ?: "{}") } catch (_: Exception) { JSONObject() }

        fun presetNames(c: Context, pid: String): List<String> = presets(c, pid).keys().asSequence().toList().sorted()

        fun savePreset(c: Context, pid: String, name: String, st: ViewState) {
            val p = presets(c, pid).put(name, st.toJson())
            prefs(c, pid).edit().putString("presets", p.toString()).apply()
        }

        fun loadPreset(c: Context, pid: String, name: String, count: Int): ViewState? {
            val o = presets(c, pid).optJSONObject(name) ?: return null
            return fromJson(o, count)
        }

        fun deletePreset(c: Context, pid: String, name: String) {
            val p = presets(c, pid)
            p.remove(name)
            prefs(c, pid).edit().putString("presets", p.toString()).apply()
        }
    }
}
