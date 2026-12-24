package com.adnogpu.newclass

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/** Local-only alerts: no credentials, course data, or push service leave the device. */
internal object ScheduleChangeNotifications {
    private const val CHANNEL = "weiclass_schedule_changes_v1"
    private const val TAG = "weiclass.schedule_changes"
    private const val ID = 2310
    private const val REQUEST = 2005
    private const val PREFS = "weiclass_schedule_notification_ui"
    private const val ASKED = "permission_requested"

    private fun manager(context: Context): NotificationManager =
        requireNotNull(context.getSystemService(NotificationManager::class.java))

    private fun ensureChannel(context: Context): NotificationManager {
        val manager = manager(context)
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL, "课表变动通知", NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "同步教务课表发现调课、停课或教室变动后提醒"
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        })
        return manager
    }

    fun enabled(context: Context): Boolean = runCatching {
        val manager = ensureChannel(context)
        (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }.getOrDefault(false)

    /** Ask automatically at most once for a configured user. A manual tap
     * opens system notification settings if the system permission was denied. */
    fun permission(activity: Activity, automatic: Boolean): Boolean = runCatching {
        ensureChannel(activity)
        if (automatic && enabled(activity)) return@runCatching true
        val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (Build.VERSION.SDK_INT >= 33 &&
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            !prefs.getBoolean(ASKED, false)) {
            if (activity.isFinishing || activity.isDestroyed) return@runCatching false
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
            prefs.edit().putBoolean(ASKED, true).apply()
            return@runCatching true
        }
        if (automatic) return@runCatching false
        activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
        true
    }.getOrDefault(false)

    /** A user-initiated diagnostic, never treated as a real timetable change. */
    fun test(context: Context): Boolean = runCatching {
        if (!enabled(context)) return@runCatching false
        val open = HomeWidgetLaunchIntent.getActivity(
            context, MainActivity::class.java, Uri.parse("newclass://changes")
        )
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_schedule_change)
            .setContentTitle("调课通知测试")
            .setContentText("这是一条测试通知，不代表教务课表发生变动。")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        manager(context).notify("weiclass.schedule_test", ID + 1, notification)
        true
    }.getOrDefault(false)

    /** Called by the application-level Flutter plugin, including WorkManager's
     * headless engine, only after a changed timetable was saved. */
    fun publish(context: Context, count: Int): Boolean = runCatching {
        if (count <= 0 || !enabled(context)) return@runCatching false
        val open = HomeWidgetLaunchIntent.getActivity(
            context, MainActivity::class.java, Uri.parse("newclass://changes")
        )
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_schedule_change)
            .setContentTitle("课表有变动")
            .setContentText("检测到 ${count} 项课表变动，点此查看详情。")
            .setStyle(Notification.BigTextStyle().bigText("检测到 ${count} 项调课、停课或教室等课表变动，点此查看详情。"))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        manager(context).notify(TAG, ID, notification)
        true
    }.getOrDefault(false)
}
