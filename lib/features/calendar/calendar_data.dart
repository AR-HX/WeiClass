import 'package:flutter/widgets.dart' show StringCharacters;

typedef SchoolTerm = ({DateTime start, DateTime end, int weeks});

const schoolCalendarNotice = '威职校历待核对，以学校通知为准';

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

enum EventKind { vacation, holiday, opening, registration, makeup, custom }

class CalendarEvent {
  CalendarEvent(
    this.kind,
    this.title,
    this.date, {
    DateTime? end,
    this.tentative = false,
  }) : end = end ?? date;

  final EventKind kind;
  final String title;
  final DateTime date;
  final DateTime end;
  final bool tentative;

  bool active(DateTime now) =>
      daysBetween(date, now) >= 0 && daysBetween(now, end) >= 0;
  int get duration => daysBetween(date, end) + 1;
  String get label => tentative ? '$title（暂定）' : title;
  String status(DateTime now) {
    final until = daysBetween(now, date);
    if (until > 0) return '还有 $until 天';
    if (daysBetween(now, end) < 0) return '已结束';
    if (duration == 1) return '今天';
    return '第 ${1 - until} 天 / 共 $duration 天';
  }

  Map<String, dynamic> toItem() => {
    'title': title,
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
    );
  }
}
