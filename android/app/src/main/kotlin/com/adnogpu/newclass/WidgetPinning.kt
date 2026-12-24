package com.adnogpu.newclass

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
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

    fun request(context: Context, qualifiedProvider: String?): Boolean = runCatching {
        val type = providers.values.firstOrNull { it.name == qualifiedProvider }
            ?: return@runCatching false
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return@runCatching false
        val component = ComponentName(context, type)
        val registered = manager.getInstalledProvidersForPackage(context.packageName, null)
            .any { it.provider == component }
        if (!registered) return@runCatching false
        // This is launcher acceptance, NOT proof the user confirmed the widget.
        manager.requestPinAppWidget(component, null, null)
    }.getOrDefault(false)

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
