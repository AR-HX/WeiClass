import 'package:newclass/data/schedule_api.dart';
import 'package:newclass/data/cookie_session.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/app.dart';
import 'package:newclass/features/schedule/schedule_screen.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/core/widgets/widget_data.dart';
import 'package:newclass/data/electricity_api.dart';
import 'package:newclass/data/electricity_service.dart';
import 'package:newclass/data/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

Future<SettingsStore> _pumpApp(
  WidgetTester tester, {
  bool configured = false,
  ScheduleService Function(SettingsStore, WidgetPublisher)?
  createScheduleService,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = SettingsStore(prefs, FakeCredentialStore());
  await store.load();
  if (configured) {
    await store.saveSetup(
      account: 'testuser',
      password: 'secret',
      roomNo: '2620',
    );
  }
  final widgets = WidgetPublisher(enabled: false);
  final electricityApi = ElectricityApi(
    client: MockClient((_) async => http.Response('unavailable', 500)),
    baseUrl: 'https://example.test/epay/wxpage/wanxiao',
  );
  addTearDown(electricityApi.close);
  await tester.pumpWidget(
    NewClassApp(
      store: store,
      electricityService: ElectricityService(
        api: electricityApi,
        store: store,
        widgets: widgets,
      ),
      scheduleService:
          createScheduleService?.call(store, widgets) ??
          ScheduleService(store: store, widgets: widgets),
      widgets: widgets,
      enablePlatformServices: false,
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

class _DelayedLoginApi extends ScheduleApi {
  _DelayedLoginApi(this.result);
  final Completer<ScheduleData> result;
  bool verified = false;
  @override
  bool get hasCookies => verified;
  @override
  String exportCookiesJson() => '{"whvc":"verified"}';
  @override
  Future<void> login({
    required String username,
    required String password,
    required String captchaUid,
    required String answer,
  }) async {
    verified = true;
  }

  @override
  Future<ScheduleData> fetchSchedule() => result.future;
  @override
  void close() {}
}

void main() {
  testWidgets(
    'rejected credentials remain unsaved, guest can return to login',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      var requests = 0;
      final store = await _pumpApp(
        t,
        createScheduleService: (store, widgets) => ScheduleService(
          store: store,
          widgets: widgets,
          apiFactory: () => ScheduleApi(
            session: CookieSession(
              client: MockClient((request) async {
                requests++;
                return http.Response('{"code":0}', 200);
              }),
            ),
          ),
        ),
      );
      await t.enterText(find.byType(TextField).first, 'demo');
      await t.enterText(find.byType(TextField).last, 'bad');
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await tap('登录并同步课表');
      expect(requests, 1);
      expect(store.showHome, isFalse);
      await tap('跳过，暂不登录');
      expect(store.showHome, isTrue);
      expect(store.account, isEmpty);
      expect(store.password, isEmpty);
      await tap('设置');
      await tap('教务账号');
      expect(find.text('登录并同步课表'), findsOneWidget);
      expect(requests, 1);
    },
  );
  testWidgets(
    'successful login keeps progress visible until auto schedule is saved',
    (t) async {
      t.view.physicalSize = const Size(420, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final pending = Completer<ScheduleData>();
      final store = await _pumpApp(
        t,
        createScheduleService: (store, widgets) => ScheduleService(
          store: store,
          widgets: widgets,
          apiFactory: () => _DelayedLoginApi(pending),
        ),
      );
      await t.enterText(find.byType(TextField).first, 'demo');
      await t.enterText(find.byType(TextField).last, 'sample');
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('登录并同步课表'));
      await t.pumpAndSettle();
      await t.tap(find.text('登录并同步课表'));
      await t.pump();
      for (var i = 0; i < 20 && !store.isConfigured; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(store.isConfigured, isTrue);
      expect(store.hasSchedule, isFalse);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('登录后会自动获取本学期课表，请稍候。'), findsOneWidget);
      expect(find.byKey(const ValueKey('main-today')), findsNothing);
      expect(
        await store.claimRefresh(
          schedule: true,
          expectedRevision: store.revision,
        ),
        isNull,
      );
      pending.complete(
        ScheduleData(
          semester: '2026-2027-1',
          timeModeId: 'test',
          weekdays: ScheduleData.weekdayNames,
          slots: ScheduleSlot.fallback,
          courses: const [
            Course(name: '自动同步课程', day: 1, weeks: [1], sections: [1, 2]),
          ],
          notes: const [],
          fetchedAt: DateTime.now(),
          weekCount: 20,
        ),
      );
      await t.pumpAndSettle();
      expect(store.hasSchedule, isTrue);
      expect(store.schedule!.courses.single.name, '自动同步课程');
      expect(find.byKey(const ValueKey('main-today')), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  test('short room codes keep the unmodified stored value', () {
    const c = Course(
      name: 'MCU',
      day: 1,
      weeks: [1],
      sections: [1, 2],
      room: 'C205ICT实训室2（物联网）',
    );
    expect(c.room, 'C205');
    expect(c.copyWith(day: 2).toJson()['room'], 'C205ICT实训室2（物联网）');
    expect(c.copyWith(room: 'X612实验室').room, 'X612');
    expect(c.copyWith(room: '东操场').room, '东操场');
  });
  testWidgets('WeiClass navigation, map, settings and about', (t) async {
    t.view.physicalSize = const Size(420, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await _pumpApp(t, configured: true);
    expect(find.text('校园'), findsNothing);
    Future<void> open(String text) async {
      final hit = find.text(text).last;
      await t.ensureVisible(hit);
      await t.pumpAndSettle();
      await t.tap(hit);
      await t.pumpAndSettle();
    }

    await t.tap(find.byKey(const ValueKey('main-week')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(find.byType(ScheduleScreen), findsNWidgets(2));
    final pages = find.byType(ScheduleScreen);
    expect(t.getTopLeft(pages.first).dx, lessThan(0));
    expect(t.getTopLeft(pages.last).dx, greaterThan(0));
    final position = t.getTopLeft(pages.first).dx;
    await t.tap(find.byKey(const ValueKey('main-today')));
    await t.pump();
    expect(t.getTopLeft(pages.first).dx, closeTo(position, 1));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('main-week')));
    await t.pumpAndSettle();
    expect(find.byType(ScheduleScreen), findsOneWidget);
    await open('学习');
    await open('校园地图');
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await open('设置');
    expect(find.text('宿舍房间号'), findsNothing);
    await t.drag(find.byType(ListView).last, const Offset(0, -450));
    await t.pumpAndSettle();
    await open('后台运行与刷新诊断');
    expect(find.byTooltip('导出诊断报告'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.tap(find.byTooltip('导出诊断报告'));
    await t.pumpAndSettle();
    expect(find.text('诊断报告'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView).last, const Offset(0, -1800));
    await t.pumpAndSettle();
    await open('关于 WeiClass');
    expect(find.text('ARHX'), findsOneWidget);
    final nature = t.widget<Text>(find.text('学生独立开发 · 第三方应用'));
    expect(nature.maxLines, 1);
    expect(nature.softWrap, false);
    await t.drag(find.byType(ListView).last, const Offset(0, -550));
    await t.pumpAndSettle();
    expect(find.text('https://github.com/AR-HX/WeiClass'), findsOneWidget);
    expect(find.text('当前安装包签名证书 SHA-256'), findsOneWidget);
    expect(find.text('adnogpu'), findsOneWidget);
    expect(find.text('https://newclass.afsmc.cn/'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
  });
}
