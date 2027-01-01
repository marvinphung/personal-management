package app.personalfinance.finance_android.calendar

import android.content.Context
import org.json.JSONArray

/** Occurrences computed by Flutter from PMV data. Times are wall-clock ISO strings. */
object CalendarSnapshot {
    data class Entry(val title: String, val start: String, val end: String, val allDay: Boolean) {
        val label get() = if (allDay) title else "$title (${start.substring(11, 16)} - ${end.substring(11, 16)})"
        /** [day] is yyyy-MM-dd; an end at midnight does not claim that day. */
        fun occursOn(day: String): Boolean {
            val first = start.substring(0, 10)
            return day == first || (day > first && end > "${day}T00:00:00")
        }
    }
    private fun prefs(context: Context) = context.getSharedPreferences("pmv_calendar_snapshot", Context.MODE_PRIVATE)
    /** Null removes everything, including on sign-out. */
    fun save(context: Context, json: String?) {
        if (json != null) parse(json)
        val edit = prefs(context).edit()
        check((if (json == null) edit.clear() else edit.putString("events", json)).commit())
    }
    /** Null means no signed-in owner has published a calendar yet. */
    fun load(context: Context): List<Entry>? = prefs(context).getString("events", null)?.let(::parse)
    private fun parse(json: String): List<Entry> {
        val array = JSONArray(json)
        return (0 until array.length()).map {
            val o = array.getJSONObject(it)
            Entry(o.getString("title"), o.getString("start"), o.getString("end"), o.getBoolean("allDay"))
        }
    }
}
