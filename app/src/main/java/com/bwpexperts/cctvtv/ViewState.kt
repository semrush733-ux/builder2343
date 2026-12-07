package com.bwpexperts.cctvtv

import android.content.Context

/**
 * Screen layout the user arranges on the TV:
 *  order  - camera indexes in display order (drag-drop / move changes it)
 *  hidden - cameras not shown
 *  main   - camera shown big in "focus" layout
 *  focus  - true = one big camera + small ones, false = equal grid
 */
class ViewState(
    val order: MutableList<Int>,
    val hidden: MutableSet<Int>,
    var main: Int,
    var focus: Boolean
) {
    fun visible(): List<Int> = order.filter { it !in hidden }

    /** Visible list with the main camera first when focus layout is on. */
    fun displayList(): List<Int> {
        val vis = visible()
        if (!focus || vis.size < 2) return vis
        val m = mainOrFirst() ?: return vis
        return listOf(m) + vis.filter { it != m }
    }

    fun mainOrFirst(): Int? {
        val vis = visible()
        return if (main in vis) main else vis.firstOrNull()
    }

    /** Swap two cameras. In focus layout, swapping with the big one makes the other one big. */
    fun swap(a: Int, b: Int) {
        if (a == b) return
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
    }

    fun save(c: Context) {
        c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("order", order.joinToString(","))
            .putString("hidden", hidden.joinToString(","))
            .putInt("main", main)
            .putBoolean("focus", focus)
            .apply()
    }

    companion object {
        private const val PREFS = "layout"

        private fun ints(s: String?): List<Int> =
            s?.split(",")?.mapNotNull { it.trim().toIntOrNull() } ?: emptyList()

        fun load(c: Context, cameraCount: Int): ViewState {
            val sp = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val valid = 0 until cameraCount
            val order = ints(sp.getString("order", null)).filter { it in valid }.distinct().toMutableList()
            for (i in valid) if (i !in order) order.add(i)
            val hidden = ints(sp.getString("hidden", null)).filter { it in valid }.toMutableSet()
            val main = sp.getInt("main", 0).let { if (it in valid) it else -1 }
            return ViewState(order, hidden, main, sp.getBoolean("focus", false))
        }
    }
}
