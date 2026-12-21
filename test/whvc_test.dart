import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newclass/data/cookie_session.dart';
import 'package:newclass/data/schedule_api.dart';

void main() {
  test('Sunday zero and empty placeholders', () {
    final courses = ScheduleApi.parseWeek([
      [
        [
          {'courseName': 'A', 'classTime': '00102'},
        ],
      ],
      [
        [
          {'courseName': 'B', 'classTime': '101,02'},
        ],
      ],
      [],
      [{}],
      null,
      [''],
      [],
    ], 17);
    expect(courses.map((c) => c.day), [7, 1]);
    expect(courses.last.sections, [1, 2]);
  });
  test(
    'WHVC login encoding',
    () => expect(
      ScheduleApi.encodePassword('test123'),
      'VzhYMlZZbXJJbEt1WUt0Z2JlMkUrUT09',
    ),
  );
  test(
    'reject corrupt classes',
    () => expect(
      () => ScheduleApi.parseWeek([
        {'courseName': 'X', 'classTime': '0'},
      ], 1),
      throwsFormatException,
    ),
  );
  test('full, incremental, changed room and expired token', () async {
    int hits = 0;
    bool expired = false;
    final api = ScheduleApi(
      session: CookieSession(
        client: MockClient((req) async {
          expect(req.url.host, 'jiaowu.whvc.edu.cn');
          dynamic data;
          switch (req.url.pathSegments.last) {
            case 'login':
              data = {'token': 'mock'};
            case 'teachingWeek':
              data = [
                for (int i = 1; i <= 3; i++) {'week': '第0$i周'},
              ];
            case 'Get_sjkbms':
              data = [
                {'mrms': 1, 'kbjcmsid': 'A'},
              ];
            default:
              hits++;
              expect(req.headers['token'], 'mock');
              data = [
                {
                  'week': int.tryParse(req.url.queryParameters['week']!) ?? 1,
                  'item': [
                    [
                      [
                        {
                          'courseName': '物联网',
                          'location': hits <= 3 ? 'C205' : 'C209',
                          'classTime': '101020304',
                        },
                      ],
                    ],
                  ],
                },
              ];
          }
          return http.Response.bytes(
            utf8.encode(jsonEncode({'code': expired ? 401 : 1, 'data': data})),
            200,
          );
        }),
      ),
    );
    await api.login(
      username: 'mock',
      password: 'test123',
      captchaUid: '',
      answer: '',
    );
    final first = await api.fetchSchedule();
    expect(first.courses.single.weeks, [1, 2, 3]);
    expect(first.courses.single.sections, [1, 2, 3, 4]);
    api.previous = first;
    final second = await api.fetchSchedule();
    expect(hits, 5);
    expect(second.courses.singleWhere((c) => c.room == 'C209').weeks, [1, 2]);
    expect(second.courses.singleWhere((c) => c.room == 'C205').weeks, [3]);
    expired = true;
    await expectLater(
      api.fetchSchedule(),
      throwsA(isA<ScheduleSessionExpiredException>()),
    );
    api.close();
  });
}
