import 'package:flutter/foundation.dart';

import '../core/models/schedule_data.dart';
import '../core/storage/settings_store.dart';
import '../core/schedule/sync_window.dart';
import '../core/widgets/widget_data.dart';

import 'schedule_api.dart';

/// Exists only while callers are waiting on the same daily operation.
class _DailyRun {
  late final Future<bool> result;
  ScheduleException? error;
  ScheduleReviewRequired? review;
  String? cookies;
}

class ScheduleService {
  ScheduleService({
    required this.store,
    required this.widgets,
    ScheduleApi Function()? apiFactory,
    this.clock = DateTime.now,
  }) : _apiFactory = apiFactory ?? (() => ScheduleApi(clock: clock));

  final DateTime Function() clock;

  final SettingsStore store;
  final WidgetPublisher widgets;
  final ScheduleApi Function() _apiFactory;

  ScheduleApi? _api;
  RefreshLease? _lease;
  static const maxCaptchaAttempts = 3;
  final _daily = <int, _DailyRun>{};
  Future<ScheduleData?>? _silent;

  bool _authenticating = false;
  final initialLoginSyncing = ValueNotifier<bool>(false);

  // Authenticate in an isolated session before touching the saved account.
  Future<bool> signIn(
    String username,
    String password, {
    Future<bool> Function(ScheduleReviewRequired)? review,
  }) async {
    if (_authenticating) throw const ScheduleBusyException();
    final account = username.trim();
    if (account.isEmpty || password.isEmpty) {
      throw const LoginException('请填写账号和密码');
    }
    final revision = store.revision;
    final api = _apiFactory();
    _authenticating = true;
    initialLoginSyncing.value = !store.showHome;
    RefreshLease? lease;
    try {
      await api.login(
        username: account,
        password: password,
        captchaUid: '',
        answer: '',
      );
      if (!api.hasCookies) throw const LoginException('教务登录未通过');
      if (revision != store.revision) throw const ScheduleException('教务账号已更改');
      lease = await store.saveVerifiedSetup(
        account: account,
        password: password,
        cookies: api.exportCookiesJson(),
        expectedRevision: revision,
      );
      final key = lease.revision;
      final run = _daily[key] = _DailyRun();
      return await (run.result = _initialSync(api, lease, run, review)
          .whenComplete(() {
            if (identical(_daily[key], run)) _daily.remove(key);
          }));
    } finally {
      api.close();
      if (lease != null) await store.releaseRefresh(lease);
      _authenticating = false;
      initialLoginSyncing.value = false;
    }
  }

  /// Login owns this lease until the first fetch finishes, including one
  /// bounded retry for a transient portal/network failure.
  Future<bool> _initialSync(
    ScheduleApi api,
    RefreshLease lease,
    _DailyRun run,
    Future<bool> Function(ScheduleReviewRequired)? review,
  ) async {
    api.previous = store.originalSchedule;
    api.forceFull = true;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _checkSession(lease);
        final data = await api.fetchSchedule();
        await _save(data, api, lease);
        await store.markScheduleAutoSyncAttempt(clock(), lease: lease);
        run.error = null;
        return true;
      } on ScheduleReviewRequired catch (error) {
        run.review = error;
        run.cookies = api.exportCookiesJson();
        if (review != null && await review(error)) {
          await _checkSession(lease);
          await _save(error.incoming, api, lease, confirmation: error);
          await store.markScheduleAutoSyncAttempt(clock(), lease: lease);
          run.error = null;
          run.review = null;
          return true;
        }
        return false;
      } on PasswordRejectedException catch (error) {
        await store.markPasswordRejected(lease);
        run.error = error;
        break;
      } catch (error) {
        if (error is ScheduleException) run.error = error;
        if (attempt != 0 || !await store.ownsRefresh(lease)) break;
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!await store.ownsRefresh(lease)) break;
        if (error is ScheduleSessionExpiredException) {
          try {
            await api.login(
              username: store.account,
              password: store.password,
              captchaUid: '',
              answer: '',
            );
            await _checkSession(lease);
            await store.saveScheduleCookies(
              api.exportCookiesJson(),
              lease: lease,
            );
          } on PasswordRejectedException {
            await store.markPasswordRejected(lease);
            break;
          } catch (_) {
            break;
          }
        }
      }
    }
    // Initial failures must not throttle a new foreground attempt for 15 minutes.
    await store.reportRefreshError(lease, widgets);
    return false;
  }

  Future<void> begin() async {
    if (ScheduleWindow.paused(clock())) throw const SchedulePausedException();
    final revision = store.revision;
    if (_lease != null) throw const ScheduleBusyException();
    final lease = await store.claimRefresh(
      schedule: true,
      expectedRevision: revision,
    );
    if (lease == null) throw const ScheduleBusyException();
    _lease = lease;
    try {
      final raw = await store.readScheduleCookies();
      if (revision != store.revision) throw const ScheduleException('教务账号已更改');
      final api = _api = _apiFactory()
        ..previous = store.originalSchedule
        ..forceFull = true;
      if (raw != null && raw.isNotEmpty) api.importCookiesJson(raw);
    } catch (_) {
      await end();
      rethrow;
    }
  }

  Future<ScheduleData?> trySilentSync() => _silent ??= _tryCookies();

  Future<ScheduleData?> _tryCookies() async {
    final api = _requireApi();
    if (!api.hasCookies) return null;
    final lease = _lease!;
    try {
      final data = await api.fetchSchedule();
      await _save(data, api, lease);
      return data;
    } on ScheduleSessionExpiredException {
      return null;
    }
  }

  // A tap during a daily fetch should share its result, including a rejection
  // or suspicious timetable. Only a skipped check needs a new manual fetch.
  Future<bool> joinDailySync(
    Future<bool> Function(ScheduleReviewRequired) ask,
  ) async {
    final revision = store.revision;
    final run = _daily[revision];
    if (run == null) return false;
    final saved = await run.result;
    if (revision != store.revision) throw const ScheduleException('教务账号已更改');
    if (run.error != null) throw run.error!;
    final review = run.review;
    if (review == null) return saved;
    if (!await ask(review)) throw const ScheduleException('已保留原课表');
    await store.saveSchedule(
      review.incoming,
      expectedRevision: revision,
      confirmation: review,
      cookies: run.cookies,
      publisher: widgets,
    );
    return true;
  }

  /// Refreshes the timetable at most once every 15 minutes without any UI.
  /// iOS only reuses saved cookies. Android can also log in through WHVC.
  Future<bool> maybeDailySilentSync({DateTime? now}) {
    final current = now ?? clock();
    if (!store.isConfigured || ScheduleWindow.paused(current)) {
      return Future.value(false);
    }
    final revision = store.revision;
    final pending = _daily[revision];
    if (pending != null) return pending.result;
    if (_authenticating) return Future.value(false);
    final run = _daily[revision] = _DailyRun();
    return run.result = _dailySync(current, revision, run).whenComplete(() {
      _daily.remove(revision);
    });
  }

  Future<bool> _dailySync(
    DateTime current,
    int revision,
    _DailyRun run, {
    ScheduleApi? verified,
  }) async {
    ScheduleApi? api = verified;
    RefreshLease? lease;
    try {
      lease = await store.claimRefresh(
        schedule: true,
        expectedRevision: revision,
        dailyAt: verified == null ? current : null,
      );
      if (lease == null || (verified == null && store.passwordRejected)) {
        return false;
      }
      final cookiesOnly = defaultTargetPlatform == TargetPlatform.iOS;
      final raw = verified == null ? await store.readScheduleCookies() : null;
      if (revision != store.revision) return false;
      if (verified == null &&
          cookiesOnly &&
          (raw == null || raw.trim().isEmpty)) {
        return false;
      }
      api ??= _apiFactory();
      api.previous = store.originalSchedule;
      if (verified != null) api.forceFull = true;
      if (raw != null && raw.isNotEmpty) {
        api.importCookiesJson(raw);
      }
      final hasCookies = api.hasCookies;
      if (cookiesOnly && !hasCookies) return false;

      if (!await store.markScheduleAutoSyncAttempt(current, lease: lease)) {
        return false;
      }
      ScheduleData? data;
      if (hasCookies) {
        try {
          data = await api.fetchSchedule();
        } on ScheduleSessionExpiredException {
          data = null;
        }
      }
      if (verified == null &&
          data == null &&
          !cookiesOnly &&
          revision == store.revision) {
        data = await _silentLoginAndFetch(api, lease);
      }
      if (data == null) throw const ScheduleSessionExpiredException();
      await _save(data, api, lease);
      return true;
    } on SchedulePausedException {
      await store.releasePausedAttempt(current, revision);
      return false;
    } on ScheduleReviewRequired catch (review) {
      run.review = review;
      run.cookies = api?.exportCookiesJson();
      return false;
    } catch (error) {
      if (error is ScheduleException &&
          error is! ScheduleSessionExpiredException) {
        run.error = error;
      }
      if (lease != null) {
        if (error is PasswordRejectedException) {
          await store.markPasswordRejected(lease);
        }
        await store.reportRefreshError(lease, widgets);
      }
      return false;
    } finally {
      api?.close();
      if (lease != null) await store.releaseRefresh(lease);
    }
  }

  Future<ScheduleData?> _silentLoginAndFetch(
    ScheduleApi api,
    RefreshLease lease,
  ) async {
    return _login(api, lease, await api.fetchCaptcha(), '');
  }

  Future<void> _checkSession(RefreshLease lease) async {
    if (!await store.ownsRefresh(lease) || store.revision != lease.revision) {
      throw const ScheduleException('账号或同步请求已更改');
    }
  }

  Future<CaptchaChallenge> fetchCaptcha() async {
    final api = _requireApi();
    await _checkSession(_lease!);
    return api.fetchCaptcha();
  }

  Future<ScheduleData> _login(
    ScheduleApi api,
    RefreshLease lease,
    CaptchaChallenge challenge,
    String answer,
  ) async {
    await _checkSession(lease);
    if (store.account.isEmpty || store.password.isEmpty) {
      throw const LoginException('请先填写教务账号和密码');
    }
    await api.login(
      username: store.account,
      password: store.password,
      captchaUid: challenge.uid,
      answer: answer,
    );
    await _checkSession(lease);
    return api.fetchSchedule();
  }

  Future<ScheduleData> loginAndSync({
    required CaptchaChallenge challenge,
    required String answer,
  }) async {
    final api = _requireApi();
    final lease = _lease!;
    try {
      final data = await _login(api, lease, challenge, answer);
      await _save(data, api, lease);
      return data;
    } on PasswordRejectedException {
      await store.markPasswordRejected(lease);
      rethrow;
    }
  }

  Future<void> confirm(ScheduleReviewRequired review) =>
      _save(review.incoming, _requireApi(), _lease!, confirmation: review);

  Future<void> reportFailure() async {
    final lease = _lease;
    if (lease != null) await store.reportRefreshError(lease, widgets);
  }

  Future<void> end() async {
    final lease = _lease;
    _lease = null;
    _silent = null;
    _api?.close();
    _api = null;
    if (lease != null) await store.releaseRefresh(lease);
  }

  ScheduleApi _requireApi() {
    final api = _api;
    if (api == null) {
      throw const ScheduleException('同步会话已结束');
    }
    return api;
  }

  Future<void> _save(
    ScheduleData data,
    ScheduleApi api,
    RefreshLease lease, {
    ScheduleReviewRequired? confirmation,
  }) async {
    await store.saveSchedule(
      data,
      expectedRevision: lease.revision,
      lease: lease,
      confirmation: confirmation,
      cookies: api.exportCookiesJson(),
      publisher: widgets,
    );
    if (!identical(store.originalSchedule, data)) {
      throw const ScheduleException('已有更新课表，已保留当前课表');
    }
  }
}
