package app.personalfinance.finance_android.calendar

import android.content.Context
import android.content.ContentUris
import android.provider.CalendarContract as C
import org.json.JSONArray

/** Read-only Google source for the one-time import. Remove with READ_CALENDAR. */
object CalendarData {
    const val ACCOUNT = "minhvu2592005@gmail.com"
    private fun prefs(context: Context) = context.getSharedPreferences("pmv_calendar", Context.MODE_PRIVATE)
    fun calendars(context: Context): List<Map<String, Any?>> {
        val p = arrayOf(C.Calendars._ID, C.Calendars.CALENDAR_DISPLAY_NAME, C.Calendars.CALENDAR_COLOR, C.Calendars.VISIBLE, C.Calendars.SYNC_EVENTS)
        val rows = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(C.Calendars.CONTENT_URI, p,
            "${C.Calendars.ACCOUNT_NAME}=? AND ${C.Calendars.ACCOUNT_TYPE}=?",
            arrayOf(ACCOUNT, "com.google"), "${C.Calendars.CALENDAR_DISPLAY_NAME} ASC")?.use { c ->
            while (c.moveToNext()) rows.add(mapOf("id" to c.getLong(0), "name" to (c.getString(1) ?: ""),
                "color" to c.getInt(2), "visible" to (c.getInt(3)==1 && c.getInt(4)==1),
                "account_name" to ACCOUNT, "account_type" to "com.google"))
        }
        return rows
    }
    fun selected(context: Context): List<Long> {
        val available = calendars(context)
        val allowed = available.map { (it["id"] as Number).toLong() }.toSet()
        val raw = prefs(context).getString("selected", null)
        if (raw == null) return available.filter { it["visible"] == true }.map { (it["id"] as Number).toLong() }
        val array = JSONArray(raw)
        return (0 until array.length()).map { array.getLong(it) }.filter { it in allowed }
    }
    fun instances(context: Context, requested: List<Long>, start: Long, end: Long): List<Map<String, Any?>> {
        require(end > start && end-start <= 400L*86400000)
        val allowed = calendars(context).map { (it["id"] as Number).toLong() }.toSet()
        val ids = requested.distinct().filter { it in allowed }
        if (ids.isEmpty()) return emptyList()
        val uri = C.Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(uri, start); ContentUris.appendId(uri, end)
        val p = arrayOf(C.Instances.EVENT_ID, C.Instances.TITLE, C.Instances.BEGIN, C.Instances.END, C.Instances.ALL_DAY, C.Instances.CALENDAR_ID, C.Instances.DISPLAY_COLOR)
        val rows = mutableListOf<Map<String, Any?>>()
        val seen = mutableSetOf<String>()
        context.contentResolver.query(uri.build(), p, "${C.Instances.CALENDAR_ID} IN (${ids.joinToString(",") { "?" }})",
            ids.map { it.toString() }.toTypedArray(), "${C.Instances.BEGIN} ASC")?.use { c ->
            while(c.moveToNext()) {
                if (!seen.add("${c.getLong(0)}:${c.getLong(2)}")) continue
                rows.add(mapOf("id" to c.getLong(0), "title" to (c.getString(1) ?: ""), "dtStart" to c.getLong(2),
                    "dtEnd" to c.getLong(3), "allDay" to (c.getInt(4)==1), "calId" to c.getLong(5), "color" to c.getInt(6)))
            }
        }
        return rows
    }
    /** Raw event rows, including cancelled or edited exceptions of recurring events. */
    fun events(context: Context, requested: List<Long>): List<Map<String, Any?>> {
        val allowed = calendars(context).map { (it["id"] as Number).toLong() }.toSet()
        val ids = requested.distinct().filter { it in allowed }
        if (ids.isEmpty()) return emptyList()
        val p = arrayOf(C.Events._ID, C.Events._SYNC_ID, C.Events.CALENDAR_ID, C.Events.TITLE, C.Events.DESCRIPTION,
            C.Events.DTSTART, C.Events.DTEND, C.Events.DURATION, C.Events.ALL_DAY, C.Events.EVENT_TIMEZONE,
            C.Events.RRULE, C.Events.RDATE, C.Events.EXRULE, C.Events.EXDATE, C.Events.ORIGINAL_ID,
            C.Events.ORIGINAL_SYNC_ID, C.Events.ORIGINAL_INSTANCE_TIME, C.Events.STATUS, C.Events.DISPLAY_COLOR)
        val rows = mutableListOf<Map<String, Any?>>()
        val cursor = checkNotNull(context.contentResolver.query(C.Events.CONTENT_URI, p,
            "${C.Events.DELETED}=0 AND ${C.Events.CALENDAR_ID} IN (${ids.joinToString(",") { "?" }})",
            ids.map { it.toString() }.toTypedArray(), "${C.Events._ID} ASC")) { "Calendar unavailable" }
        cursor.use { c ->
            fun text(i: Int) = if (c.isNull(i)) null else c.getString(i)
            fun long(i: Int) = if (c.isNull(i)) null else c.getLong(i)
            while (c.moveToNext()) rows.add(mapOf("id" to c.getLong(0), "syncId" to text(1), "calId" to c.getLong(2),
                "title" to text(3), "note" to text(4), "start" to long(5), "end" to long(6), "duration" to text(7),
                "allDay" to (c.getInt(8)==1), "sameZone" to sameZone(text(9)), "rrule" to text(10), "rdate" to text(11),
                "exrule" to text(12), "exdate" to text(13), "originalId" to long(14), "originalSyncId" to text(15),
                "originalTime" to long(16), "cancelled" to (!c.isNull(17) && c.getInt(17)==C.Events.STATUS_CANCELED),
                "color" to c.getInt(18)))
        }
        return rows
    }
    /** Recurrence can be copied as wall time only when both zones always agree. */
    private fun sameZone(id: String?): Boolean {
        val device = java.util.TimeZone.getDefault()
        if (id == null || id == device.id) return true
        val zone = java.util.TimeZone.getTimeZone(id)
        return zone.rawOffset == device.rawOffset && !zone.useDaylightTime() && !device.useDaylightTime()
    }
}
