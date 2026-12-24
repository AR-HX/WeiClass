import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/features/calendar/calendar_data.dart';
import 'package:newclass/features/calendar/calendar_store.dart';
import 'package:newclass/features/calendar/campus_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _legacyYear = {
  'year': 2026,
  'terms': [
    {'start': '2026-09-07', 'end': '2027-01-15', 'weeks': 19},
    {'start': '2027-02-22', 'end': '2027-06-25', 'weeks': 18},
  ],
  'events': [
    {'kind': 'registration', 'title': '老生报到', 'date': '2026-09-06'},
    {'kind': 'opening', 'title': '老生开始上课', 'date': '2026-09-07'},
    {'kind': 'registration', 'title': '普本新生报到', 'date': '2026-09-14'},
    {'kind': 'registration', 'title': '专转本新生报到', 'date': '2026-09-15'},
    {'kind': 'opening', 'title': '专转本新生开始上课', 'date': '2026-09-16'},
    {'kind': 'holiday', 'title': '中秋节', 'date': '2026-09-25'},
    {
      'kind': 'holiday',
      'title': '国庆节',
      'date': '2026-10-01',
      'end': '2026-10-07',
    },
    {'kind': 'opening', 'title': '普本新生开始上课', 'date': '2026-10-08'},
    {'kind': 'holiday', 'title': '元旦', 'date': '2027-01-01'},
    {
      'kind': 'vacation',
      'title': '寒假',
      'date': '2027-01-16',
      'end': '2027-02-20',
    },
    {'kind': 'registration', 'title': '报到注册', 'date': '2027-02-21'},
    {'kind': 'opening', 'title': '开始上课', 'date': '2027-02-22'},
    {'kind': 'holiday', 'title': '清明节', 'date': '2027-04-05'},
    {'kind': 'holiday', 'title': '劳动节', 'date': '2027-05-01'},
    {'kind': 'holiday', 'title': '端午节', 'date': '2027-06-09'},
    {
      'kind': 'vacation',
      'title': '暑假',
      'date': '2027-06-26',
      'end': '2027-08-28',
      'tentative': true,
    },
  ],
};

String legacyFeed() => jsonEncode({
  'version': 1,
  'updated': DateTime.utc(2026, 1, 1).toIso8601String(),
  'source': 'https://www.nustti.edu.cn/56/list.htm',
  'calendars': [_legacyYear],
});

String feed({int revision = 1}) {
  final data = jsonDecode(builtInCalendarJson) as Map<String, dynamic>;
  data['updated'] = builtInCalendar.updated
      .add(Duration(seconds: revision))
      .toIso8601String();
  return jsonEncode(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('恢复备份替换已加载的个人倒计时并重发桌面，不重复旧项', () async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime(2026, 12, 14);
    final sent = <List<Map<String, dynamic>>>[];
    final calendar = CalendarStore(
      clock: () => today,
      publish: (rows) async => sent.add(rows),
    );
    addTearDown(calendar.dispose);
    await calendar.save(
      replacement: CalendarEvent(EventKind.custom, '旧活动', today),
    );
    await prefs.setString(
      CalendarStore.customKey,
      jsonEncode([CalendarEvent(EventKind.custom, '新活动', today).toItem()]),
    );
    await calendar.reloadCustom();
    await calendar.reloadCustom();
    expect(
      calendar
          .events(today)
          .where((e) => e.kind == EventKind.custom)
          .single
          .title,
      '新活动',
    );
    expect(sent.last.map((e) => e['title']), isNot(contains('旧活动')));
    await prefs.remove(CalendarStore.customKey);
    await calendar.reloadCustom();
    expect(sent.last.map((e) => e['title']), isNot(contains('新活动')));
  });

  test('官方学期、考试周、假期和待通知节日与PDF一致', () {
    expect(
      jsonDecode(File('calendar.json').readAsStringSync()),
      jsonDecode(builtInCalendarJson),
    );
    expect(schoolTerm('2026-2027-1'), (
      start: DateTime(2026, 8, 31),
      end: DateTime(2027, 1, 17),
      weeks: 20,
    ));
    expect(schoolTerm('2026-2027-2'), (
      start: DateTime(2027, 3, 1),
      end: DateTime(2027, 7, 18),
      weeks: 20,
    ));
    expect(schoolTerm('2027-2028-1'), isNull);
    expect(isVacation(DateTime(2027, 1, 16).toUtc()), isFalse);
    expect(isVacation(DateTime(2027, 1, 18)), isTrue);
    expect(isVacation(DateTime(2027, 2, 26)), isTrue);
    expect(isVacation(DateTime(2027, 2, 27)), isFalse);
    expect(isVacation(DateTime(2027, 7, 19)), isTrue);
    expect(isVacation(DateTime(2027, 8, 30)), isFalse);
    final year = builtInCalendar.years.single;
    expect(
      year.sourcePage,
      'https://www.whvc.edu.cn/2026/0828/c190a137149/page.htm',
    );
    final exams = year.events.where((e) => e.kind == EventKind.exam).toList();
    expect(exams.map((e) => dateKey(e.date)), ['2027-01-11', '2027-07-12']);
    expect(exams.map((e) => dateKey(e.end)), ['2027-01-17', '2027-07-18']);
    expect(
      year.events
          .where((e) => e.kind == EventKind.makeup)
          .map((e) => dateKey(e.date)),
      ['2026-09-20', '2026-10-10'],
    );
    final festival = year.events.firstWhere((e) => e.title == '元旦');
    expect(festival.kind, EventKind.festival);
    expect(festival.label, '元旦（调休待通知）');
    expect(isVacation(festival.date), isFalse);
    expect(
      daysBetween(DateTime(2026, 12, 14, 23, 59), DateTime(2027, 1, 18)),
      35,
    );
    expect(daysBetween(DateTime(2028, 2, 28), DateTime(2028, 3)), 2);
  });

  test('拒绝上游错误学校、缺失来源、无效日期和周数', () {
    for (final raw in [
      legacyFeed(),
      feed().replaceFirst('WHVC', 'NUSTTI'),
      feed().replaceFirst(
        'https://www.whvc.edu.cn/2026',
        'https://example.com/2026',
      ),
      feed().replaceFirst('2027-02-26', '2027-02-30'),
      feed().replaceFirst('"weeks":20', '"weeks":19'),
    ]) {
      expect(() => CalendarFeed.decode(raw), throwsA(anything));
    }
  });

  test('升级清理上游旧缓存，保留个人倒计时，自动同步与重启均使用威职数据', () async {
    final today = DateTime(2026, 12, 22);
    final personal = CalendarEvent(
      EventKind.custom,
      '期末复习',
      DateTime(2027, 1, 5),
    );
    final raw = jsonEncode([personal.toItem()]);
    SharedPreferences.setMockInitialValues({
      'calendar.feed.v1': legacyFeed(),
      'calendar.attempt.v1': 41,
      'calendar.success.v1': 41,
      CalendarStore.customKey: raw,
      'settings.password': 'keep',
      'calendar.feed.v1.user': 'keep',
    });
    final snapshots = <List<Map<String, dynamic>>>[];
    var remote = feed(revision: 3).replaceFirst('2027-08-29', '2027-08-30');
    CalendarStore make() => CalendarStore(
      clock: () => today,
      download: () async => remote,
      publish: (items) async => snapshots.add(items),
    );
    final store = make();
    addTearDown(store.dispose);
    await store.load();
    final prefs = await SharedPreferences.getInstance();
    for (final key in CalendarStore.legacyKeys) {
      expect(prefs.containsKey(key), isFalse);
    }
    expect(prefs.getString(CalendarStore.customKey), raw);
    expect(prefs.getString('settings.password'), 'keep');
    expect(prefs.getString('calendar.feed.v1.user'), 'keep');
    expect(store.term('2026-2027-1')?.weeks, 20);
    expect(store.vacation(DateTime(2027, 1, 16)), isFalse);
    expect(store.vacation(DateTime(2027, 1, 18)), isTrue);
    await store.refresh(force: true);
    expect(prefs.getString(CalendarStore.cacheKey), remote);
    expect(store.vacation(DateTime(2027, 8, 30)), isTrue);
    final cached = remote;
    remote = legacyFeed();
    await store.refresh(force: true);
    expect(store.failed, isTrue);
    expect(prefs.getString(CalendarStore.cacheKey), cached);
    remote = feed(revision: 2);
    await store.refresh(force: true);
    expect(store.failed, isTrue);
    expect(prefs.getString(CalendarStore.cacheKey), cached);
    final restored = make();
    addTearDown(restored.dispose);
    await restored.load();
    expect(
      restored.updated,
      builtInCalendar.updated.add(const Duration(seconds: 3)),
    );
    await store.clearCache();
    expect(prefs.containsKey(CalendarStore.cacheKey), isFalse);
    expect(store.vacation(DateTime(2027, 8, 30)), isFalse);
    for (final snapshot in snapshots) {
      expect(
        snapshot.where((row) => row['title'] == '期末复习').single,
        personal.toItem(),
      );
      expect(
        snapshot.any(
          (row) => row['title'] == '寒假' && row['date'] == '2027-01-18',
        ),
        isTrue,
      );
      expect(snapshot.any((row) => row['date'] == '2027-01-16'), isFalse);
    }
    await expectLater(
      store.save(replacement: CalendarEvent(EventKind.vacation, '寒假', today)),
      throwsArgumentError,
    );
  });

  testWidgets('非强制刷新限频并保持经核对的离线校历', (tester) async {
    var count = 0;
    var now = DateTime(2026, 12, 24, 15);
    final store = CalendarStore(
      clock: () => now,
      download: () async {
        count++;
        return feed();
      },
      publish: (_) async {},
    );
    await store.refresh();
    await store.refresh();
    expect(count, 1);
    now = DateTime(2026, 12, 25, 8);
    await store.refresh();
    expect(count, 2);
    expect(store.term('2026-2027-2')?.start, DateTime(2027, 3, 1));
    store.dispose();
  });

  test('本地自定义事件独立存储，编辑与删除均重新发布', () async {
    SharedPreferences.setMockInitialValues({CalendarStore.cacheKey: 'broken'});
    var latest = <Map<String, dynamic>>[];
    CalendarStore make() => CalendarStore(
      clock: () => DateTime(2026, 12, 14),
      publish: (items) async {
        latest = items;
      },
    );
    final store = make();
    final event = CalendarEvent(
      EventKind.custom,
      '答辩',
      DateTime(2026, 12, 13),
      end: DateTime(2026, 12, 15),
    );
    await store.save(replacement: event);
    expect(latest.first, event.toItem());
    final restored = make();
    await restored.load();
    final original = restored.events(DateTime(2026, 12, 14)).first;
    expect(original.title, '答辩');
    final moved = CalendarEvent(
      EventKind.custom,
      '毕业答辩',
      DateTime(2026, 12, 16),
    );
    await restored.save(original: original, replacement: moved);
    expect(latest.first, moved.toItem());
    await restored.save(original: moved);
    expect(latest.first['title'], '元旦（调休待通知）');
  });

  testWidgets('午夜自动移除过期个人事件并发布', (tester) async {
    var now = DateTime(2027, 1, 1, 23, 59, 59);
    var latest = <Map<String, dynamic>>[];
    final store = CalendarStore(
      clock: () => now,
      download: () async => feed(),
      publish: (items) async {
        latest = items;
      },
    );
    await store.save(
      replacement: CalendarEvent(EventKind.custom, '活动', localDay(now)),
    );
    await store.refresh();
    expect(latest.any((row) => row['title'] == '活动'), isTrue);
    now = DateTime(2027, 1, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(latest.any((row) => row['title'] == '活动'), isFalse);
    store.dispose();
  });

  testWidgets('首页摘要进入校历，新增、编辑、删除自定义倒计时', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CalendarCard(now: DateTime(2026, 12, 14))),
      ),
    );
    expect(find.text('距周末 5 天'), findsOneWidget);
    expect(find.text('寒假'), findsOneWidget);
    expect(find.text('还有 35 天'), findsOneWidget);
    await tester.tap(find.text('校历倒计时'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026–2027 学年'), findsOneWidget);
    await tester.tap(find.text('添加倒计时'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入名称'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '期末考');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('期末考'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '期末考一');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('期末考一'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(find.text('期末考一'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
