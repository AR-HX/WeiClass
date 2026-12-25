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
    private const val LEGACY_CHANNEL = "weiclass_schedule_changes_v1"
    private const val CHANNEL = "weiclass_schedule_changes_heads_up_v2"
    private const val TAG = "weiclass.schedule_changes"
    private const val ID = 2310
    private const val REQUEST = 2005
    private const val PREFS = "weiclass_schedule_notification_ui"
    private const val ASKED = "permission_requested"

    private fun manager(context: Context): NotificationManager =
        requireNotNull(context.getSystemService(NotificationManager::class.java))

    /** Channel importance is immutable after creation. Preserve an existing
     * user-muted/demoted channel instead of creating an alternate noisy one. */
    private fun channel(context: Context): String {
        val manager = manager(context)
        if (manager.getNotificationChannel(CHANNEL) != null) return CHANNEL
        val old = manager.getNotificationChannel(LEGACY_CHANNEL)
        if (old != null && (old.importance < NotificationManager.IMPORTANCE_DEFAULT ||
                old.sound == null || (Build.VERSION.SDK_INT >= 29 && old.hasUserSetImportance()))) {
            return LEGACY_CHANNEL
        }
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL, "课表变动悬浮提醒", NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "同步教务课表发现调课、停课或教室变动后提醒，可在系统中管理横幅"
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        })
        return CHANNEL
    }

    fun enabled(context: Context): Boolean = runCatching {
        val manager = manager(context)
        val channelId = channel(context)
        (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(channelId)?.importance != NotificationManager.IMPORTANCE_NONE
    }.getOrDefault(false)

    /** Ask automatically at most once for a configured user. A manual tap
     * opens system notification settings if the system permission was denied. */
    fun permission(activity: Activity, automatic: Boolean): Boolean = runCatching {
        val channelId = channel(activity)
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
        try {
            activity.startActivity(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, channelId))
        } catch (_: Exception) {
            activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
        }
        true
    }.getOrDefault(false)

    /** A user-initiated diagnostic, never treated as a real timetable change. */
    fun test(context: Context): Boolean = runCatching {
        if (!enabled(context)) return@runCatching false
        val open = HomeWidgetLaunchIntent.getActivity(
            context, MainActivity::class.java, Uri.parse("newclass://changes")
        )
        val notification = Notification.Builder(context, channel(context))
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
        val notification = Notification.Builder(context, channel(context))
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
