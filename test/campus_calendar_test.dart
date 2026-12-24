import 'dart:convert';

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

String feed({int day = 1}) => jsonEncode({
  'version': 1,
  'updated': DateTime.utc(2026, 1, day).toIso8601String(),
  'source': 'https://www.nustti.edu.cn/56/list.htm',
  'calendars': [_legacyYear],
});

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

  test('未核实的校历不显示学期和假期，日期运算仍按本地日期', () {
    expect(schoolTerm('2026-2027-1'), isNull);
    expect(schoolTerm('2026-2027-2'), isNull);
    expect(isVacation(DateTime(2027, 1, 16).toUtc()), isFalse);
    expect(isVacation(DateTime(2027, 8, 28)), isFalse);
    final store = CalendarStore();
    addTearDown(store.dispose);
    expect(store.events(DateTime(2026, 12, 22), includePast: true), isEmpty);
    expect(
      daysBetween(DateTime(2026, 12, 14, 23, 59), DateTime(2027, 1, 16)),
      33,
    );
    expect(daysBetween(DateTime(2028, 2, 28), DateTime(2028, 3)), 2);
  });

  test('升级时清理旧版校历缓存，刷新和重启均仅发布个人倒计时', () async {
    final today = DateTime(2026, 12, 22);
    final personal = CalendarEvent(
      EventKind.custom,
      '期末复习',
      DateTime(2027, 1, 5),
    );
    final raw = jsonEncode([personal.toItem()]);
    SharedPreferences.setMockInitialValues({
      CalendarStore.cacheKey: feed(),
      'calendar.attempt.v1': 41,
      'calendar.success.v1': 41,
      CalendarStore.customKey: raw,
      'settings.password': 'keep',
      'calendar.feed.v1.user': 'keep',
    });
    final snapshots = <List<Map<String, dynamic>>>[];
    CalendarStore make() => CalendarStore(
      clock: () => today,
      publish: (items) async => snapshots.add(items),
    );
    final store = make();
    addTearDown(store.dispose);
    await store.load();
    final prefs = await SharedPreferences.getInstance();
    for (final key in CalendarStore.cacheKeys) {
      expect(prefs.containsKey(key), isFalse);
    }
    expect(prefs.getString(CalendarStore.customKey), raw);
    expect(prefs.getString('settings.password'), 'keep');
    expect(prefs.getString('calendar.feed.v1.user'), 'keep');
    expect(store.term('2026-2027-1'), isNull);
    expect(store.vacation(DateTime(2027, 1, 16)), isFalse);
    expect(store.events(today).single.title, '期末复习');
    await store.refresh(force: true);
    await store.clearCache();
    final restored = make();
    addTearDown(restored.dispose);
    await restored.load();
    expect(snapshots, isNotEmpty);
    for (final snapshot in snapshots) {
      expect(snapshot, [personal.toItem()]);
    }
    await expectLater(
      store.save(replacement: CalendarEvent(EventKind.vacation, '寒假', today)),
      throwsArgumentError,
    );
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
    expect(latest, isEmpty);
  });

  testWidgets('午夜自动移除过期个人事件并发布', (tester) async {
    var now = DateTime(2027, 1, 1, 23, 59, 59);
    var latest = <Map<String, dynamic>>[];
    final store = CalendarStore(
      clock: () => now,
      publish: (items) async {
        latest = items;
      },
    );
    await store.save(
      replacement: CalendarEvent(EventKind.custom, '活动', localDay(now)),
    );
    await store.refresh();
    expect(latest.single['title'], '活动');
    now = DateTime(2027, 1, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(latest, isEmpty);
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
    expect(find.text(schoolCalendarNotice), findsOneWidget);
    expect(find.text('寒假'), findsNothing);
    await tester.tap(find.text('校历倒计时'));
    await tester.pumpAndSettle();
    expect(find.text('威职校历待核对'), findsOneWidget);
    expect(find.text('寒假'), findsNothing);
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
