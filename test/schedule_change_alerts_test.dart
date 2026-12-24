import 'package:campus_bridge/campus_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/schedule/schedule_change_alerts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('newclass/native');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(backgroundChannel, null);
  });

  test('调课提醒只把变动项数交给本地后台桥，拒绝通知不会抛错', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(backgroundChannel, (call) async {
      calls.add(call);
      return false;
    });
    await ScheduleChangeAlerts.publish(0);
    expect(calls, isEmpty);
    await ScheduleChangeAlerts.publish(2);
    expect(calls.single.method, 'scheduleChangeAlert');
    expect(calls.single.arguments, {'count': 2});
    messenger.setMockMethodCallHandler(backgroundChannel, (_) async {
      throw PlatformException(code: 'permission_denied');
    });
    await ScheduleChangeAlerts.publish(1);
  });

  test('授权、状态和主动测试通知使用独立原生方法', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add(call);
      return true;
    });
    expect(await ScheduleChangeAlerts.request(automatic: true), isTrue);
    expect(await ScheduleChangeAlerts.status(), isTrue);
    expect(await ScheduleChangeAlerts.testNotification(), isTrue);
    expect(calls.map((call) => call.method), [
      'scheduleNotificationPermission',
      'scheduleNotificationStatus',
      'testScheduleNotification',
    ]);
    expect(calls.first.arguments, {'automatic': true});
  });
}
