import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/planner_bridge.dart';
import 'calendar_data.dart';

class CalendarStore extends ChangeNotifier {
  CalendarStore({this.publish = publishCountdowns, this.clock = DateTime.now});
  static const cacheKey = 'calendar.feed.v1';
  static const customKey = 'calendar.custom.v1';
  static const _attemptKey = 'calendar.attempt.v1';
  static const _successKey = 'calendar.success.v1';
  static const cacheKeys = [cacheKey, _attemptKey, _successKey];
  final Future<void> Function(List<Map<String, dynamic>>) publish;
  final DateTime Function() clock;
  List<CalendarEvent> _custom = [];
  bool _loaded = false;
  Future<void>? _loading;
  Future<void>? _refreshing;
  Future<void>? _publication;
  Timer? _midnight;

  // No verified WHVC calendar is available. Never substitute another school.
  SchoolTerm? term(String semester) => null;

  bool vacation(DateTime day) => false;

  List<CalendarEvent> events(DateTime day, {bool includePast = false}) {
    final result = [..._custom];
    if (!includePast) {
      result.removeWhere((event) => daysBetween(day, event.end) < 0);
    }
    result.sort((a, b) {
      final order = a.date.compareTo(b.date);
      if (order != 0) return order;
      return b.kind.index.compareTo(a.kind.index);
    });
    return result;
  }

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    // Migration from v1.8.8: ignore the old feed even if removal fails.
    // Only these three exact cache keys are removed; personal events stay.
    for (final key in cacheKeys) {
      try {
        if (prefs.containsKey(key)) await prefs.remove(key);
      } catch (_) {
        // A storage failure must not prevent reading personal countdowns.
      }
    }
    await _readCustom(prefs);
    _loaded = true;
  }

  Future<void> reloadCustom() async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await _readCustom(prefs);
  }

  Future<void> _readCustom(SharedPreferences prefs) async {
    _custom = [];
    try {
      final items = jsonDecode(prefs.getString(customKey) ?? '[]') as List;
      for (final item in items) {
        try {
          _custom.add(CalendarEvent.read(item, custom: true));
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      // A corrupt entry must not prevent the remaining personal items.
    }
    await _changed();
  }

  Future<void> _changed() async {
    notifyListeners();
    final items = events(clock()).map((event) => event.toItem()).toList();
    // Preserve publication order when a refresh completes during an edit.
    final previous = _publication;
    final next = _publication = () async {
      await previous;
      try {
        await publish(items);
      } catch (_) {
        // The projection is retried on resume, independently of data storage.
      }
    }();
    await next;
    if (identical(_publication, next)) _publication = null;
  }

  Future<void> save({
    CalendarEvent? original,
    CalendarEvent? replacement,
  }) async {
    await load();
    if (replacement != null && replacement.kind != EventKind.custom) {
      throw ArgumentError('只能保存个人倒计时');
    }
    final next = [..._custom];
    if (original != null) next.remove(original);
    if (replacement != null) next.add(replacement);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      customKey,
      jsonEncode(next.map((e) => e.toItem()).toList()),
    )) {
      throw StateError('保存失败');
    }
    _custom = next;
    await _changed();
  }

  Future<void> clearCache() async {
    if (_refreshing != null) throw StateError('校历正在刷新');
    await (_refreshing = _clearFeed().whenComplete(() => _refreshing = null));
  }

  Future<void> _clearFeed() async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    for (final key in cacheKeys) {
      if (!await prefs.remove(key)) throw StateError('校历缓存清理失败');
    }
    // Republish personal countdowns only, including after a cache clear.
    if (_loaded) {
      await _changed();
    } else {
      await load();
    }
  }

  Future<void> refresh({bool force = false}) =>
      _refreshing ??= _refresh(force).whenComplete(() => _refreshing = null);

  Future<void> _refresh(bool force) async {
    final loaded = _loaded;
    await load();
    if (loaded && !force) await _changed();
    final now = clock().toLocal();
    if (!force) {
      _midnight?.cancel();
      _midnight = Timer(
        DateTime(now.year, now.month, now.day + 1).difference(now),
        () async {
          await _refreshing;
          await refresh();
        },
      );
    }
    // Manual refresh also rereads personal events locally, never a remote feed.
    if (force && loaded) await reloadCustom();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }
}
