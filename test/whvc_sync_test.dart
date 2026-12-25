import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/widgets/widget_data.dart';
import 'package:newclass/core/background/background_tasks_io.dart';
import 'package:newclass/data/cookie_session.dart';
import 'package:newclass/data/schedule_api.dart';
import 'package:newclass/data/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

class _RetryApi extends ScheduleApi {
  bool verified = false;
  int logins = 0, fetches = 0;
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
    logins++;
  }

  @override
  Future<ScheduleData> fetchSchedule() async {
    if (++fetches == 1) {
      throw const ScheduleNetworkException('temporary outage');
    }
    return ScheduleData(
      semester: '2026-2027-1',
      timeModeId: 'test',
      weekdays: ScheduleData.weekdayNames,
      slots: ScheduleSlot.fallback,
      courses: const [
        Course(name: 'automatic', day: 1, weeks: [1], sections: [1, 2]),
      ],
      notes: const [],
      fetchedAt: DateTime.now(),
    );
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'verified login retries the first failed fetch without asking user',
    () async {
      SharedPreferences.setMockInitialValues({});
      final credentials = FakeCredentialStore();
      final store = SettingsStore(
        await SharedPreferences.getInstance(),
        credentials,
      );
      await store.load();
      final api = _RetryApi();
      final service = ScheduleService(
        store: store,
        widgets: WidgetPublisher(enabled: false),
        apiFactory: () => api,
      );
      expect(await service.signIn('demo', 'sample'), isTrue);
      expect(api.logins, 1);
      expect(api.fetches, 2);
      expect(credentials.cookies, contains('verified'));
      expect(store.schedule!.courses.single.name, 'automatic');
      expect(store.scheduleAutoSyncAttempt, isNotNull);
      expect(service.initialLoginSyncing.value, isFalse);
      store.dispose();
    },
  );

  test(
    'WHVC no room, throttle, background renewal, outage keeps cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final alerts = <int>[];
      final store = SettingsStore(
        await SharedPreferences.getInstance(),
        FakeCredentialStore(),
        changeNotifier: (count) async => alerts.add(count),
      );
      await store.load();
      expect(store.isConfigured, isFalse);
      int logins = 0;
      bool down = false;
      ScheduleApi create() => ScheduleApi(
        session: CookieSession(
          client: MockClient((req) async {
            if (down) return http.Response('', 503);
            dynamic data;
            final path = req.url.pathSegments.last;
            if (path != 'login' &&
                req.headers['token'] == 'old' &&
                store.hasSchedule) {
              return http.Response('{"code":401}', 200);
            }
            switch (path) {
              case 'login':
                data = {'token': ++logins == 1 ? 'old' : 'new'};
              case 'teachingWeek':
                data = [
                  {'week': 1},
                ];
              case 'Get_sjkbms':
                data = [
                  {'kbjcmsid': 'mode', 'mrms': '1'},
                ];
              default:
                data = [
                  {
                    'week': 1,
                    'item': [
                      [
                        [
                          {
                            'courseName': 'test',
                            'classTime': '20102',
                            'location': logins == 1 ? 'A' : 'B',
                          },
                        ],
                      ],
                    ],
                  },
                ];
            }
            return http.Response(jsonEncode({'code': 1, 'data': data}), 200);
          }),
        ),
      );
      final service = ScheduleService(
        store: store,
        widgets: WidgetPublisher(enabled: false),
        apiFactory: create,
      );
      expect(await service.signIn('demo', 'sample'), true);
      expect(store.isConfigured, isTrue);
      expect(logins, 1);
      expect(store.schedule!.courses.single.room, 'A');
      expect(alerts, isEmpty);
      expect(await service.maybeDailySilentSync(), false);
      await runBackgroundRefresh(
        store,
        scheduleApi: create,
        clock: () => DateTime.now().add(const Duration(minutes: 31)),
      );
      expect(logins, 2);
      expect(store.schedule!.courses.single.room, 'B');
      expect(alerts, [1]);
      down = true;
      await expectLater(
        service.signIn('other', 'wrong'),
        throwsA(isA<ScheduleException>()),
      );
      expect(store.account, 'demo');
      expect(store.password, 'sample');
      expect(
        await service.maybeDailySilentSync(
          now: DateTime.now().add(const Duration(hours: 1)),
        ),
        false,
      );
      expect(store.schedule!.courses.single.room, 'B');
      expect(alerts, [1]);
      store.dispose();
    },
  );
}
