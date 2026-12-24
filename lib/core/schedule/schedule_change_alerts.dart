import 'package:campus_bridge/campus_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// UI and WorkManager use the application-level native bridge for local
/// notifications. No account, timetable contents, or remote server involved.
class ScheduleChangeAlerts {
  static const _native = MethodChannel('newclass/native');
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> publish(int count) async {
    if (!_android || count <= 0) return;
    try {
      await backgroundChannel.invokeMethod<bool>('scheduleChangeAlert', {
        'count': count,
      });
    } catch (_) {
      // Notification denial or platform failure must not undo a successful sync.
    }
  }

  static Future<bool> request({required bool automatic}) async {
    if (!_android) return false;
    try {
      return await _native.invokeMethod<bool>(
            'scheduleNotificationPermission',
            {'automatic': automatic},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> testNotification() async {
    if (!_android) return false;
    try {
      return await _native.invokeMethod<bool>('testScheduleNotification') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> status() async {
    if (!_android) return false;
    try {
      return await _native.invokeMethod<bool>('scheduleNotificationStatus') ??
          false;
    } catch (_) {
      return false;
    }
  }
}
