import 'dart:convert';

import 'package:flutter/widgets.dart' show StringCharacters;

typedef SchoolTerm = ({DateTime start, DateTime end, int weeks});

const schoolSource = 'https://www.whvc.edu.cn/190/list.htm';
const schoolId = 'WHVC';

// Civil dates are local. Only subtract UTC representations of their fields so
// that a 23- or 25-hour local day still counts as exactly one calendar day.
DateTime localDay(DateTime instant) {
  final d = instant.toLocal();
  return DateTime(d.year, d.month, d.day);
}

int daysBetween(DateTime from, DateTime to) {
  DateTime utc(DateTime value) {
    final d = value.toLocal();
    return DateTime.utc(d.year, d.month, d.day);
  }

  return utc(to).difference(utc(from)).inDays;
}

String dateKey(DateTime date) =>
    localDay(date).toIso8601String().split('T').first;

void _check(bool valid) {
  if (!valid) throw const FormatException('校历数据无效');
}

DateTime _date(String value) {
  final result = DateTime.parse(value);
  _check(
    dateKey(result) == value && result.year >= 1900 && result.year <= 2200,
  );
  return result;
}

enum EventKind {
  vacation,
  holiday,
  opening,
  registration,
  makeup,
  custom,
  exam,
  activity,
  festival,
}

class CalendarEvent {
  CalendarEvent(
    this.kind,
    this.title,
    this.date, {
    DateTime? end,
    this.tentative = false,
    this.endTentative = false,
  }) : end = end ?? date;

  final EventKind kind;
  final String title;
  final DateTime date;
  final DateTime end;
  final bool tentative;
  final bool endTentative;

  bool active(DateTime now) =>
      daysBetween(date, now) >= 0 && daysBetween(now, end) >= 0;
  int get duration => daysBetween(date, end) + 1;
  String get displayTitle => kind == EventKind.festival
      ? '$title（调休待通知）'
      : endTentative
      ? '$title（结束待通知）'
      : title;
  String get label => tentative ? '$displayTitle（暂定）' : displayTitle;
  String status(DateTime now) {
    final until = daysBetween(now, date);
    if (until > 0) return '还有 $until 天';
    if (daysBetween(now, end) < 0) return '已结束';
    if (duration == 1) return '今天';
    return '第 ${1 - until} 天 / 共 $duration 天';
  }

  Map<String, dynamic> toItem() => {
    'title': displayTitle,
    'date': dateKey(date),
    if (end != date) 'end': dateKey(end),
    'tentative': tentative,
  };

  factory CalendarEvent.read(Map<String, dynamic> json, {bool custom = false}) {
    final kind = custom
        ? EventKind.custom
        : EventKind.values.byName(json['kind']);
    final title = (json['title'] as String).trim();
    final date = _date(json['date']);
    final end = json['end'] == null ? date : _date(json['end']);
    _check(
      title.isNotEmpty && title.characters.length <= 40 && !end.isBefore(date),
    );
    _check(custom || kind != EventKind.custom);
    return CalendarEvent(
      kind,
      title,
      date,
      end: end,
      tentative: json['tentative'] as bool? ?? false,
      endTentative:
          !custom &&
          kind == EventKind.vacation &&
          (json['endTentative'] as bool? ?? false),
    );
  }
}

class CalendarYear {
  CalendarYear(
    this.year,
    this.terms,
    this.events, {
    required this.sourcePage,
    required this.sourcePdf,
    required this.sourceSha256,
    required this.published,
    required this.notes,
  });
  final int year;
  final List<SchoolTerm> terms;
  final List<CalendarEvent> events;
  final String sourcePage, sourcePdf, sourceSha256;
  final DateTime published;
  final List<String> notes;

  static bool officialUrl(String value, {required bool pdf}) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'www.whvc.edu.cn' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        (pdf
            ? uri.path.startsWith('/_upload/article/files/') &&
                  uri.path.toLowerCase().endsWith('.pdf')
            : uri.path.endsWith('/page.htm'));
  }

  factory CalendarYear.read(Map<String, dynamic> json) {
    final year = json['year'] as int;
    final sourcePage = json['sourcePage'] as String;
    final sourcePdf = json['sourcePdf'] as String;
    final sourceSha256 = json['sourceSha256'] as String;
    final published = _date(json['published']);
    final notes = List<String>.from(json['notes'] as List);
    _check(
      officialUrl(sourcePage, pdf: false) &&
          officialUrl(sourcePdf, pdf: true) &&
          RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sourceSha256) &&
          published.year <= year &&
          published.year >= year - 1 &&
          notes.length <= 10 &&
          notes.every((n) => n.trim().isNotEmpty && n.length <= 300),
    );

    final terms = [
      for (final t in json['terms'] as List)
        (
          start: _date(t['start']),
          end: _date(t['end']),
          weeks: t['weeks'] as int,
        ),
    ];
    _check(year >= 2026 && year <= 2200 && terms.length == 2);
    final events = [
      for (final e in json['events'] as List) CalendarEvent.read(e),
    ];
    _check(events.length <= 100);
    final keys = <String>{};
    for (final event in events) {
      _check(
        !event.date.isBefore(DateTime(year, 8)) &&
            event.end.isBefore(DateTime(year + 1, 10)) &&
            keys.add('${event.title}/${dateKey(event.date)}'),
      );
      _check(event.duration <= (event.kind == EventKind.vacation ? 101 : 15));
    }
    for (final term in terms) {
      _check(
        term.weeks >= 15 &&
            term.weeks <= 24 &&
            daysBetween(term.start, term.end) ~/ 7 + 1 == term.weeks &&
            events.any(
              (e) => e.kind == EventKind.opening && e.date == term.start,
            ) &&
            events.any(
              (e) =>
                  e.kind == EventKind.registration &&
                  daysBetween(e.date, term.start) >= 0 &&
                  daysBetween(e.date, term.start) <= 7,
            ),
      );
    }
    final breaks = events.where((e) => e.kind == EventKind.vacation).toList();
    _check(breaks.length == 2 && breaks.every((e) => e.duration >= 15));
    final winter = breaks.singleWhere((e) => e.title == '寒假');
    final summer = breaks.singleWhere((e) => e.title == '暑假');
    _check(
      terms.first.start.year == year &&
          terms.first.end.year == year + 1 &&
          terms.last.start.year == year + 1 &&
          terms.last.end.year == year + 1 &&
          winter.date.isAfter(terms.first.end) &&
          winter.end.isBefore(terms.last.start) &&
          summer.date.isAfter(terms.last.end),
    );
    return CalendarYear(
      year,
      terms,
      events,
      sourcePage: sourcePage,
      sourcePdf: sourcePdf,
      sourceSha256: sourceSha256,
      published: published,
      notes: notes,
    );
  }
}

class CalendarFeed {
  CalendarFeed(this.updated, this.years);
  final DateTime updated;
  final List<CalendarYear> years;

  factory CalendarFeed.decode(String raw, {bool bundled = false}) {
    _check(raw.length <= 128 * 1024);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    _check(json['version'] == 2 && json['school'] == schoolId);
    final updated = DateTime.parse(json['updated']);
    _check(
      updated.isUtc &&
          (bundled ||
              !updated.isAfter(
                DateTime.now().toUtc().add(const Duration(days: 1)),
              )),
    );
    final years = [
      for (final y in json['calendars'] as List) CalendarYear.read(y),
    ];
    _check(
      years.isNotEmpty &&
          years.length <= 3 &&
          (bundled ||
              years.every((year) => year.year <= DateTime.now().year + 1)),
    );
    for (var i = 1; i < years.length; i++) {
      _check(years[i].year > years[i - 1].year);
    }
    return CalendarFeed(updated, years);
  }
}

// The bundled feed is generated from the checked official PDF. The same
// schema is used by the maintainer-published WHVC JSON.
const builtInCalendarJson = r'''
{
  "version": 2,
  "school": "WHVC",
  "updated": "2026-12-24T11:48:00Z",
  "calendars": [
    {
      "year": 2026,
      "sourcePage": "https://www.whvc.edu.cn/2026/0828/c190a137149/page.htm",
      "sourcePdf": "https://www.whvc.edu.cn/_upload/article/files/18/c7/a788feba4eda98786bcd0f7ab605/6fd1fe6d-d600-4bbf-8e04-38773108629b.pdf",
      "sourceSha256": "46bb2c7c948390525c5fd82d73383e224f0896dbf8a75416270a36fdf91732c8",
      "published": "2026-08-28",
      "notes": [
        "2027年元旦、清明、劳动、端午等节假日调休安排由学校另行通知；仅显示节日日期，不推定停课。",
        "寒假自2027年1月18日开始，校历标注6周，2月27–28日返校；倒计时区间截至返校前一天。",
        "暑假自2027年7月19日开始，校历标注6周，结束日期为按6周推算，返校安排以学校通知为准。"
      ],
      "terms": [
        {
          "start": "2026-08-31",
          "end": "2027-01-17",
          "weeks": 20
        },
        {
          "start": "2027-03-01",
          "end": "2027-07-18",
          "weeks": 20
        }
      ],
      "events": [
        {
          "kind": "registration",
          "title": "学生返校",
          "date": "2026-08-29",
          "end": "2026-08-30"
        },
        {
          "kind": "opening",
          "title": "正式上课",
          "date": "2026-08-31"
        },
        {
          "kind": "registration",
          "title": "新生报到",
          "date": "2026-09-04"
        },
        {
          "kind": "activity",
          "title": "新生入学教育、专业教育、岗位认知和上课开始",
          "date": "2026-09-07"
        },
        {
          "kind": "makeup",
          "title": "补10月6日（星期二）的课",
          "date": "2026-09-20"
        },
        {
          "kind": "holiday",
          "title": "中秋节",
          "date": "2026-09-25",
          "end": "2026-09-27"
        },
        {
          "kind": "holiday",
          "title": "国庆节",
          "date": "2026-10-01",
          "end": "2026-10-07"
        },
        {
          "kind": "activity",
          "title": "军训",
          "date": "2026-10-09",
          "end": "2026-10-22"
        },
        {
          "kind": "makeup",
          "title": "补10月7日（星期三）的课",
          "date": "2026-10-10"
        },
        {
          "kind": "festival",
          "title": "元旦",
          "date": "2027-01-01"
        },
        {
          "kind": "exam",
          "title": "期末考试周",
          "date": "2027-01-11",
          "end": "2027-01-17"
        },
        {
          "kind": "vacation",
          "title": "寒假",
          "date": "2027-01-18",
          "end": "2027-02-26"
        },
        {
          "kind": "registration",
          "title": "学生返校",
          "date": "2027-02-27",
          "end": "2027-02-28"
        },
        {
          "kind": "opening",
          "title": "正式上课",
          "date": "2027-03-01"
        },
        {
          "kind": "festival",
          "title": "清明节",
          "date": "2027-04-05"
        },
        {
          "kind": "festival",
          "title": "劳动节",
          "date": "2027-05-01"
        },
        {
          "kind": "festival",
          "title": "端午节",
          "date": "2027-06-09"
        },
        {
          "kind": "exam",
          "title": "期末考试周",
          "date": "2027-07-12",
          "end": "2027-07-18"
        },
        {
          "kind": "vacation",
          "title": "暑假",
          "date": "2027-07-19",
          "end": "2027-08-29",
          "endTentative": true
        }
      ]
    }
  ]
}
''';

final builtInCalendar = CalendarFeed.decode(builtInCalendarJson, bundled: true);
