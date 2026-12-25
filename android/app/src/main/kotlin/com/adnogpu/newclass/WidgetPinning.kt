package com.adnogpu.newclass

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import com.adnogpu.newclass.widget.*

/** The application ID is not the Kotlin namespace. Use actual provider classes. */
internal object WidgetPinning {
    val providers = mapOf(
        "schedule" to TodayScheduleWidgetProvider::class.java,
        "electricity" to ElectricityWidgetProvider::class.java,
        "combined" to CombinedWidgetProvider::class.java,
        "tasks" to TasksWidgetProvider::class.java,
        "countdown" to CountdownWidgetProvider::class.java,
        "nextClass" to NextClassWidgetProvider::class.java,
        "weekSchedule" to WeekScheduleWidgetProvider::class.java,
        "weather" to CampusWeatherWidgetProvider::class.java,
        "cat" to CampusCatWidgetProvider::class.java,
    )

    /** True means a new widget ID was observed, not merely that a launcher
     * claimed it accepted the request. Never bypass the launcher's consent. */
    fun request(context: Context, qualifiedProvider: String?, complete: (Boolean) -> Unit) {
        val type = providers.values.firstOrNull { it.name == qualifiedProvider }
            ?: return complete(false)
        val component = ComponentName(context, type)
        val manager = AppWidgetManager.getInstance(context)
        val before = runCatching { manager.getAppWidgetIds(component).toSet() }
            .getOrElse { return complete(false) }
        val accepted = runCatching {
            manager.isRequestPinAppWidgetSupported &&
                manager.getInstalledProvidersForPackage(context.packageName, null).any { it.provider == component } &&
                manager.requestPinAppWidget(component, null, null)
        }.getOrDefault(false)
        if (!accepted) return complete(false)
        val handler = Handler(Looper.getMainLooper())
        var remaining = 10
        lateinit var poll: Runnable
        poll = Runnable {
            val added = runCatching { manager.getAppWidgetIds(component).any { it !in before } }.getOrDefault(false)
            if (added || --remaining <= 0) complete(added)
            else handler.postDelayed(poll, 500)
        }
        handler.postDelayed(poll, 500)
    }

    fun info(context: Context): Map<String, Any?> = runCatching<Map<String, Any?>> {
        val manager = AppWidgetManager.getInstance(context)
        val registered = manager.getInstalledProvidersForPackage(context.packageName, null)
            .map { it.provider }.toSet()
        mapOf(
            "pinSupported" to manager.isRequestPinAppWidgetSupported,
            "registered" to providers.values.count { ComponentName(context, it) in registered },
        )
    }.getOrDefault(mapOf("pinSupported" to null, "registered" to null))
}
