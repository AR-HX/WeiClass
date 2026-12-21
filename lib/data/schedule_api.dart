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
    try {
      final now = DateTime.now();
      final weeks = ((await _post('teachingWeek'))['data'] as List)
          .map((e) => int.tryParse('${e['week']}'))
          .whereType<int>()
          .where((w) => w > 0 && w <= 35)
          .toSet();
      final modes = (await _post('Get_sjkbms'))['data'] as List;
      final mode =
          modes.where((e) => '${e['mrms']}' == '1').firstOrNull ?? modes.first;
      final id = mode['kbjcmsid'].toString();
      Future<Map> load(String week) async {
        final reply = await _post('student/curriculum', {
          'week': week,
          'kbjcmsid': id,
        });
        return (reply['data'] as List).first as Map;
      }

      final current = await load('');
      if (weeks.isEmpty ||
          weeks.length != weeks.reduce((a, b) => a > b ? a : b)) {
        throw const FormatException();
      }
      final week = int.parse('${current['week']}');
      if (!weeks.contains(week)) throw const FormatException();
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
          old == null ||
          old.semester != term ||
          old.timeModeId != id ||
          old.weekCount != weeks.reduce((a, b) => a > b ? a : b) ||
          old.fetchedAt.day != now.day ||
          old.fetchedAt.month != now.month;
      final refresh = full
          ? weeks
          : {week, if (weeks.contains(week + 1)) week + 1};
      final courses = <Course>[];
      if (!full) {
        for (final c in old.courses) {
          final keep = c.weeks.where((w) => !refresh.contains(w)).toList();
          if (keep.isNotEmpty) courses.add(c.copyWith(weeks: keep));
        }
      }
      for (final w in refresh) {
        final page = w == week ? current : await load('$w');
        if ('${page['week']}' != '$w') throw const FormatException();
        courses.addAll(parseWeek(page['item'], w));
      }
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
        notes: const [],
        fetchedAt: now,
        currentWeekHint: week,
        weekCount: weeks.reduce((a, b) => a > b ? a : b),
      );
    } on ScheduleException {
      rethrow;
    } catch (_) {
      throw const ScheduleException('威职课表格式或周次异常，未覆盖本地数据');
    }
  }

  static List<Course> parseWeek(dynamic items, int week) {
    final result = <Course>[];
    void visit(dynamic cell) {
      if (cell is List) {
        for (final entry in cell) {
          visit(entry);
        }
        return;
      }
      if (cell == null) return;
      if (cell is! Map) throw const FormatException();
      final name = (cell['courseName'] ?? '').toString().trim();
      if (name.isEmpty) {
        if (cell.isNotEmpty &&
            !cell.containsKey('courseName') &&
            !cell.containsKey('classTime')) {
          throw const FormatException();
        }
        return;
      }
      final time = '${cell['classTime']}';
      if (!RegExp(r'^[1-7]([0-9]{2})+$').hasMatch(time)) {
        throw const FormatException();
      }
      final sections = [
        for (int i = 1; i < time.length; i += 2)
          int.parse(time.substring(i, i + 2)),
      ];
      if (sections.any((s) => s < 1 || s > 24)) throw const FormatException();
      result.add(
        Course(
          name: name,
          day: int.parse(time[0]),
          sections: sections,
          weeks: [week],
          teacher: (cell['teacherName'] ?? '').toString(),
          room: (cell['location'] ?? '').toString(),
        ),
      );
    }

    if (items is! List) throw const FormatException();
    visit(items);
    return result;
  }
}
