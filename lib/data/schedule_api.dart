import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../core/models/schedule_data.dart';
import '../core/models/course.dart';
import '../core/schedule/sync_window.dart';

import 'cookie_session.dart';

class ScheduleException implements Exception {
  const ScheduleException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SchedulePausedException extends ScheduleException {
  const SchedulePausedException() : super(ScheduleWindow.message);
}

class ScheduleNetworkException extends ScheduleException {
  const ScheduleNetworkException(super.message);
}

class ScheduleSessionExpiredException extends ScheduleException {
  const ScheduleSessionExpiredException([super.message = '登录状态已失效']);
}

class LoginException extends ScheduleException {
  const LoginException(super.message);
}

class PasswordRejectedException extends LoginException {
  const PasswordRejectedException() : super('账号或密码错误，请在设置中核对后再同步');
}

class ScheduleMaintenanceException extends ScheduleException {
  const ScheduleMaintenanceException() : super('教务系统维护或暂不可用，请稍后再试');
}

class ScheduleBusyException extends ScheduleException {
  const ScheduleBusyException() : super('课表正在同步，请稍后查看');
}

class CaptchaRejectedException extends LoginException {
  const CaptchaRejectedException() : super('验证码错误');
}

class CaptchaChallenge {
  const CaptchaChallenge({required this.uid, required this.imageBytes});

  final String uid;
  final Uint8List imageBytes;
}

class ScheduleApi {
  ScheduleApi({
    CookieSession? session,
    DateTime Function() clock = DateTime.now,
  }) : session = session ?? CookieSession() {
    // A login or redirect chain can straddle the start of the night window.
    this.session.beforeSend = () {
      if (ScheduleWindow.paused(clock())) throw const SchedulePausedException();
    };
  }

  static const casBase = 'https://jiaowu.whvc.edu.cn';
  static const jwBase = casBase;
  static const casService = '$casBase/sjd/';
  final CookieSession session;
  ScheduleData? previous;
  bool forceFull = false;
  String _token = '';
  bool get hasCookies => _token.isNotEmpty;
  void close() => session.close();
  String exportCookiesJson() => jsonEncode({'whvc': _token});
  void importCookiesJson(String raw) {
    _token = '';
    try {
      final value = jsonDecode(raw)['whvc'];
      if (value is String) _token = value;
    } catch (_) {}
  }

  // WHVC mobile web client uses JSON text, PKCS7, then two base64 passes.
  static String encodePassword(String password) {
    final cipher = PaddedBlockCipher('AES/ECB/PKCS7')
      ..init(
        true,
        PaddedBlockCipherParameters<KeyParameter, Null>(
          KeyParameter(Uint8List.fromList(utf8.encode('qzkj1kjghd=876&*'))),
          null,
        ),
      );
    final bytes = cipher.process(
      Uint8List.fromList(utf8.encode(jsonEncode(password))),
    );
    return base64Encode(ascii.encode(base64Encode(bytes)));
  }

  Future<Map> _post(String path, [Map<String, String>? params]) async {
    final uri = Uri.parse('$casBase/bzb_njwhd/$path')
        .replace(queryParameters: params);
    try {
      final response = await session.post(
        uri,
        followRedirects: false,
        headers: {
          'Referer': casService,
          'Origin': casBase,
          'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
          if (_token.isNotEmpty) 'token': _token,
        },
      );
      if ([401, 403].contains(response.statusCode)) {
        throw const ScheduleSessionExpiredException();
      }
      if (response.statusCode != 200) {
        throw const ScheduleMaintenanceException();
      }
      final obj = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      if ('${obj['code']}' == '401') {
        throw const ScheduleSessionExpiredException();
      }
      if ('${obj['code']}' != '1') {
        if (path == 'login') {
          if (RegExp('密码错误|密码不正确|账号或密码')
              .hasMatch('${obj['Msg'] ?? obj['msg']}')) {
            throw const PasswordRejectedException();
          }
          throw const LoginException('威职登录未通过，请在移动教务确认账号状态');
        }
        throw const ScheduleException('威职教务未返回课表，请稍后刷新');
      }
      return obj;
    } on ScheduleException {
      rethrow;
    } catch (_) {
      throw const ScheduleNetworkException('威职教务暂时不可用，已保留原课表');
    }
  }

  Future<CaptchaChallenge> fetchCaptcha() async =>
      CaptchaChallenge(uid: '', imageBytes: Uint8List(0));
  Future<String> requestServiceTicket({
    required String service,
    required String username,
    required String password,
    required String captchaUid,
    required String answer,
  }) async => throw const ScheduleException('威职暂未接入空教室查询');

  Future<void> login({
    required String username,
    required String password,
    required String captchaUid,
    required String answer,
  }) async {
    _token = '';
    final obj = await _post('login', {
      'userNo': username.trim(),
      'pwd': encodePassword(password),
      'encode': '1',
      'captchaData': '',
      'codeVal': '',
    });
    final data = obj['data'];
    if (data is! Map ||
        data['token'] is! String ||
        (data['token'] as String).isEmpty) {
      throw const LoginException('登录未完成，请检查威职移动教务');
    }
    _token = data['token'] as String;
  }

  Future<ScheduleData> fetchSchedule() async {
    if (!hasCookies) throw const ScheduleSessionExpiredException();
    var stage = '教学周';
    try {
      final now = DateTime.now();
      int? number(dynamic value) {
        final match = RegExp(r'^第?\s*([0-9]{1,2})\s*周?$')
            .firstMatch('$value'.trim());
        return match == null ? null : int.tryParse(match[1]!);
      }

      final rawWeeks = (await _post('teachingWeek'))['data'];
      final weeks = <int>{};
      if (rawWeeks is List) {
        for (final row in rawWeeks) {
          final w = number(row is Map ? row['week'] : row);
          if (w != null && w >= 1 && w <= 35) weeks.add(w);
        }
      }
      stage = '节次模式';
      final modes = (await _post('Get_sjkbms'))['data'];
      String id = '';
      if (modes is List) {
        for (final mode in modes.whereType<Map>()) {
          id = (mode['kbjcmsid'] ?? '').toString();
          if ('${mode['mrms']}' == '1') break;
          id = '';
        }
      }
      Future<Map> load(String week) async {
        stage = week.isEmpty ? '当前周数据' : '第$week周数据';
        final reply = await _post('student/curriculum', {
          'week': week,
          'kbjcmsid': id,
        });
        final data = reply['data'];
        if (data is Map) return data;
        if (data is List && data.isNotEmpty && data.first is Map)
          return data.first as Map;
        throw const FormatException();
      }

      final current = await load('');
      stage = '当前周编号';
      final week = number(current['week']) ?? number(current['zc']);
      if (week == null || week < 1 || week > 35) throw const FormatException();
      weeks.add(week);
      final dates = current['date'];
      final firstDay = dates is List && dates.isNotEmpty && dates.first is Map
          ? DateTime.tryParse("${dates.first['mxrq']}".replaceAll('/', '-'))
          : null;
      final monday = SemesterCalendar.mondayOf(firstDay ?? now)
          .subtract(Duration(days: 7 * (week - 1)));
      final fall = monday.month >= 7;
      final year = monday.year - (fall ? 0 : 1);
      final term = '$year-${year + 1}-${fall ? 1 : 2}';
      final old = previous;
      final full =
          forceFull ||
          old == null ||
          old.semester != term ||
          old.timeModeId != id ||
          old.weekCount != weeks.reduce((a, b) => a > b ? a : b) ||
          old.fetchedAt.day != now.day ||
          old.fetchedAt.month != now.month;
      final refresh = <int>{
        week,
        if (weeks.contains(week + 1)) week + 1,
        if (full) ...weeks,
      };
      final courses = <Course>[];
      final done = <int>{};
      final missed = <int>[];
      for (final w in refresh) {
        try {
          final page = w == week ? current : await load('$w');
          stage = '第$w周编号';
          final returned = number(page['week'] ?? page['zc']);
          if (returned != w) throw const FormatException();
          stage = '第$w周课程节次';
          courses.addAll(parseWeek(page['item'], w));
          done.add(w);
        } on FormatException {
          if (w == week) rethrow;
          missed.add(w);
        }
      }
      if (old != null && old.semester == term) {
        for (final c in old.courses) {
          final keep = c.weeks.where((w) => !done.contains(w)).toList();
          if (keep.isNotEmpty) courses.add(c.copyWith(weeks: keep));
        }
      }
      stage = '合并课表';
      final merged = <String, Course>{};
      for (final c in courses) {
        final key = jsonEncode([c.name, c.teacher, c.room, c.day, c.sections]);
        final list = {...?merged[key]?.weeks, ...c.weeks}.toList()..sort();
        merged[key] = c.copyWith(weeks: list);
      }
      if (merged.isEmpty) throw const ScheduleException('教务返回空课表，已保留原课表');
      final maxSection = courses
          .expand((c) => c.sections)
          .fold<int>(10, (a, b) => a > b ? a : b);
      return ScheduleData(
        semester: term,
        timeModeId: id,
        weekdays: ScheduleData.weekdayNames,
        slots: [
          for (int i = 1; i <= maxSection; i += 2)
            ScheduleSlot(
              label: '$i,${i + 1}节',
              sections: [i, i + 1],
              timeRange: '',
            ),
        ],
        courses: merged.values.toList(),
        notes: [if (missed.isNotEmpty) '未更新周次 ${missed.join(",")}'],
        fetchedAt: now,
        currentWeekHint: week,
        weekCount: weeks.reduce((a, b) => a > b ? a : b),
      );
    } on ScheduleException {
      rethrow;
    } catch (_) {
      throw ScheduleException('威职同步失败（$stage），已保留本地数据');
    }
  }

  static List<Course> parseWeek(dynamic items, int week) {
    final result = <Course>[];
    void visit(dynamic cell, int? column) {
      if (cell is List) {
        for (final entry in cell) {
          visit(entry, column);
        }
        return;
      }
      if (cell == null || cell == '' || cell == false) return;
      if (cell is! Map) throw const FormatException();
      final name = (cell['courseName'] ?? '').toString().trim();
      if (name.isEmpty) {
        if (cell.containsKey('kcmc') || cell.containsKey('name'))
          throw const FormatException();
        return;
      }
      final raw = (cell['classTime'] ?? '').toString().trim();
      final time = raw.replaceAll(RegExp(r'[,，;\s]'), '');
      if (!RegExp(r'^[0-7]([0-9]{2})+$').hasMatch(time)) {
        throw const FormatException();
      }
      final day = column ?? (time[0] == '0' ? 7 : int.parse(time[0]));
      final sections = [
        for (int i = 1; i < time.length; i += 2)
          int.parse(time.substring(i, i + 2)),
      ];
      if (sections.any((s) => s < 1 || s > 24)) throw const FormatException();
      result.add(
        Course(
          name: name,
          day: day,
          sections: sections,
          weeks: [week],
          teacher: (cell['teacherName'] ?? '').toString(),
          room: (cell['location'] ?? '').toString(),
        ),
      );
    }

    if (items is! List) throw const FormatException();
    // The mobile client stores Sunday first, irrespective of display order.
    if (items.length == 7 && items.every((v) => v == null || v is List)) {
      for (int i = 0; i < 7; i++) {
        visit(items[i], i == 0 ? 7 : i);
      }
    } else {
      visit(items, null);
    }
    return result;
  }
}
