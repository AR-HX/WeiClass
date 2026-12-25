package com.adnogpu.newclass

import android.app.Application
import android.content.res.Configuration
import com.adnogpu.bridge.CampusBridgePlugin
import com.adnogpu.newclass.widget.TodayScheduleWidgetProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class CampusApplication : Application(), CampusBridgePlugin.Host {
    private var nightMode = Configuration.UI_MODE_NIGHT_UNDEFINED

    override fun onCreate() {
        super.onCreate()
        nightMode = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        LegacyNotificationCleanup.start(this)
        runCatching { TodayScheduleWidgetProvider.scheduleRefresh(this, null) }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val mode = newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK
        if (mode != nightMode) {
            nightMode = mode
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scheduleChangeAlert" -> result.success(ScheduleChangeNotifications.publish(this, call.argument<Int>("count") ?: 0))
            "weatherDemand" -> result.success(mapOf("widget" to false))
            else -> result.notImplemented()
        }
    }
}
