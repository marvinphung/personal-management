package app.personalfinance.finance_android.calendar

import io.flutter.plugin.common.BinaryMessenger
import java.nio.ByteBuffer
import android.app.Activity
import org.robolectric.Robolectric
import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.widget.TextView
import app.personalfinance.finance_android.R
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowContentResolver

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[35])
class CalendarUnitTest {
    private val context get()=RuntimeEnvironment.getApplication()
    @Before fun provider() {
        ShadowContentResolver.registerProviderInternal("com.android.calendar",object:ContentProvider() {
            override fun onCreate()=true
            override fun getType(uri:Uri):String?=null
            override fun insert(uri:Uri,values:ContentValues?):Uri?=null
            override fun delete(uri:Uri,selection:String?,args:Array<out String>?)=0
            override fun update(uri:Uri,values:ContentValues?,selection:String?,args:Array<out String>?)=0
            override fun query(uri:Uri,p:Array<out String>?,selection:String?,args:Array<out String>?,sort:String?):Cursor {
                if(uri.path!!.contains("calendars")) {
                    assertArrayEquals(arrayOf(CalendarData.ACCOUNT,"com.google"),args)
                    return MatrixCursor(p!!).apply {
                        addRow(arrayOf<Any>(1L,"Visible",0xFF356A59,1,1))
                        addRow(arrayOf<Any>(2L,"Hidden",0xFF356A59,0,1))
                    }
                }
                return MatrixCursor(p!!)
            }
        })
        context.getSharedPreferences("pmv_calendar",0).edit().clear().commit()
    }
    @Test fun bridgeStartsWithoutCalendarPermissionAndClosesCleanly() {
        val activity=Robolectric.buildActivity(Activity::class.java).setup().get()
        Shadows.shadowOf(context).denyPermissions(Manifest.permission.READ_CALENDAR)
        val messenger=object: BinaryMessenger {
            override fun send(channel:String, message:ByteBuffer?) {}
            override fun send(channel:String,message:ByteBuffer?,callback:BinaryMessenger.BinaryReply?) {callback?.reply(null)}
            override fun setMessageHandler(channel:String,handler:BinaryMessenger.BinaryMessageHandler?) {}
        }
        val bridge=CalendarBridge(activity,messenger)
        bridge.close()
    }
    @Test fun importSelectionDefaultsToVisibleSyncedCalendars() {
        assertEquals(listOf(1L),CalendarData.selected(context))
    }
    @Test fun snapshotDaysUseExclusiveMidnightEndAndSignOutClearsThem() {
        CalendarSnapshot.save(context,"""[{"title":"Night","start":"2027-01-05T22:00:00","end":"2027-01-06T02:00:00","allDay":false},
            {"title":"Trip","start":"2027-01-05T00:00:00","end":"2027-01-06T00:00:00","allDay":true}]""")
        val (night,trip)=CalendarSnapshot.load(context)!!
        assertEquals("Night (22:00 - 02:00)",night.label);assertEquals("Trip",trip.label)
        assertTrue(night.occursOn("2027-01-06"));assertFalse(night.occursOn("2027-01-07"));assertFalse(night.occursOn("2027-01-04"))
        assertTrue(trip.occursOn("2027-01-05"));assertFalse(trip.occursOn("2027-01-06"))
        CalendarSnapshot.save(context,null)
        assertNull(CalendarSnapshot.load(context))
    }
    @Test fun widgetShowsPublishedEventsWithoutCalendarPermission() {
        Shadows.shadowOf(context).denyPermissions(Manifest.permission.READ_CALENDAR)
        val today=java.text.SimpleDateFormat("yyyy-MM-dd",java.util.Locale.US).format(java.util.Date())
        CalendarSnapshot.save(context,"""[{"title":"Họp","start":"${today}T09:00:00","end":"${today}T10:00:00","allDay":false}]""")
        val manager=Shadows.shadowOf(AppWidgetManager.getInstance(context))
        val id=manager.createWidget(CalendarWidgetProvider::class.java,R.layout.calendar_widget)
        CalendarWidgetProvider.update(context)
        assertEquals("Họp (09:00 - 10:00)",manager.getViewFor(id).findViewById<TextView>(R.id.calendar_widget_events).text.toString())
    }
    @Test fun widgetRendersActualMonthDaysAndOpensCalendarWithoutFlutter() {
        CalendarSnapshot.save(context,"[]")
        val manager=Shadows.shadowOf(AppWidgetManager.getInstance(context))
        val id=manager.createWidget(CalendarWidgetProvider::class.java,R.layout.calendar_widget)
        CalendarWidgetProvider.update(context)
        val root=manager.getViewFor(id)
        var dayCount=0
        for(i in 0 until 42) {
            val res=context.resources.getIdentifier("cal_day_$i","id",context.packageName)
            if(root.findViewById<TextView>(res).text.isNotEmpty())dayCount++
        }
        assertTrue(dayCount in 28..31)
        assertTrue(root.findViewById<TextView>(R.id.calendar_widget_events).text.contains("Không có sự kiện"))
        root.findViewById<TextView>(R.id.calendar_widget_day_title).performClick()
        val intent=Shadows.shadowOf(context).nextStartedActivity
        assertEquals(CalendarWidgetProvider.ACTION_OPEN_CALENDAR,intent.action)
        assertTrue(intent.getStringExtra("date")!!.matches(Regex("\\d{4}-\\d{2}-\\d{2}")))
    }
}
