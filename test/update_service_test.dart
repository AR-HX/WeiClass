import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/update/apk_installer.dart';
import 'package:newclass/core/update/update_settings.dart';
import 'package:newclass/features/update/update_dialog.dart';
import 'package:newclass/features/update/update_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newclass/data/update_service.dart';

Map<String, dynamic> _payload({
  int code = 12,
  String versionName = '1.0.2',
  String notes = 'Automated build',
}) => {
  'versionName': versionName,
  'versionCode': code,
  'apk': 'WeiClass-$versionName.apk',
  'sha256': 'a' * 64,
  'size': 84 * 1024 * 1024,
  'publishedAt': '2026-11-25T11:00:00Z',
  'notes': notes,
};

String _signed(Map<String, dynamic> payload, {bool good = true}) => jsonEncode({
  'payload': base64Encode(utf8.encode(jsonEncode(payload))),
  'signature': base64Encode([good ? 7 : 8]),
});

Future<void> _showTask(
  WidgetTester tester,
  Map<String, dynamic> task,
  Future<Object?> Function(MethodCall) handler,
) async {
  SharedPreferences.setMockInitialValues({});
  const channel = MethodChannel('newclass/native');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  await tester.pumpWidget(const MaterialApp(home: Scaffold()));
  final download = UpdateDownload.fromMap(task);
  showUpdateDialog(
    tester.element(find.byType(Scaffold)),
    download.info,
    download: download,
  );
  await tester.pumpAndSettle();
}

Future<void> _resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

void main() {
  test('parses update metadata and builds a pinned WeiClass release URL', () {
    final info = UpdateInfo.fromJson(_payload());
    expect(info.versionName, '1.0.2');
    expect(info.versionCode, 12);
    expect(info.apk, 'WeiClass-1.0.2.apk');
    expect(info.sizeMb, closeTo(84, 0.01));
    expect(
      info.downloadUrl,
      'https://github.com/AR-HX/WeiClass/releases/download/v1.0.2/WeiClass-1.0.2.apk',
    );
  });

  test('rejects unsafe or incomplete metadata', () {
    expect(
      () => UpdateInfo.fromJson({..._payload(), 'apk': '../evil.apk'}),
      throwsA(isA<UpdateException>()),
    );
    expect(
      () => UpdateInfo.fromJson({..._payload(), 'sha256': 'abc'}),
      throwsA(isA<UpdateException>()),
    );
    expect(
      () => UpdateInfo.fromJson({..._payload(), 'versionCode': 0}),
      throwsA(isA<UpdateException>()),
    );
  });

  test('compares version codes', () {
    expect(UpdateService.isNewer(12, 3), isTrue);
    expect(UpdateService.isNewer(3, 3), isFalse);
    expect(UpdateService.isNewer(2, 3), isFalse);
  });

  test('compares dotted version names', () {
    expect(UpdateService.compareVersionNames('1.1.2', '1.1.1'), greaterThan(0));
    expect(UpdateService.compareVersionNames('1.1', '1.1.0'), 0);
    expect(
      UpdateService.compareVersionNames('1.10.0', '1.9.9'),
      greaterThan(0),
    );
    expect(
      UpdateService.compareVersionNames('v1.0.2', '1.0.1'),
      greaterThan(0),
    );
  });

  test('combines every release between installed and latest versions', () {
    final info = UpdateInfo.fromJson({
      ..._payload(code: 30, versionName: '1.1.2', notes: 'latest fix'),
      'history': [
        {'versionName': '1.1.2', 'notes': 'latest fix'},
        {'versionName': '1.1.1', 'notes': 'middle fix'},
        {'versionName': '1.1.0', 'notes': 'old feature'},
        {'versionName': '1.0.13', 'notes': 'already installed'},
      ],
    });

    final upgrade = info.forUpgradeFrom('1.1.0');
    expect(upgrade.notes, contains('## 1.1.2'));
    expect(upgrade.notes, contains('latest fix'));
    expect(upgrade.notes, contains('## 1.1.1'));
    expect(upgrade.notes, contains('middle fix'));
    expect(upgrade.notes, isNot(contains('old feature')));
    expect(upgrade.notes, isNot(contains('already installed')));
    expect(upgrade.publishedAt, DateTime.utc(2026, 11, 25, 11));
  });

  test('keeps latest notes unchanged for a single-version upgrade', () {
    final info = UpdateInfo.fromJson({
      ..._payload(code: 30, versionName: '1.1.2', notes: 'latest fix'),
      'history': [
        {'versionName': '1.1.2', 'notes': 'latest fix'},
        {'versionName': '1.1.1', 'notes': 'middle fix'},
      ],
    });

    final upgrade = info.forUpgradeFrom('1.1.1');
    expect(upgrade.notes, 'latest fix');
    expect(upgrade.notes, isNot(contains('## 1.1.2')));
  });

  test('keeps latest notes when the installed version is unknown', () {
    final info = UpdateInfo.fromJson({
      ..._payload(versionName: '1.1.2'),
      'history': [
        {'versionName': '1.1.1', 'notes': 'middle fix'},
      ],
    });
    expect(info.forUpgradeFrom('').notes, 'Automated build');
  });

  test('falls back to top-level notes when history is unavailable', () {
    final info = UpdateInfo.fromJson(
      _payload(versionName: '1.1.2', notes: 'fallback notes'),
    );
    expect(info.forUpgradeFrom('1.0.13').notes, 'fallback notes');
  });

  test('falls back to a signed mirror when GitHub cannot connect', () async {
    final calls = <String>[];
    final service = UpdateService(
      verifyManifest: (payload, signature) async => signature.first == 7,
      client: MockClient((request) async {
        calls.add(request.url.host);
        calls.add(request.url.path);
        expect(request.url.scheme, 'https');
        expect(request.url.path, contains('signed-version.json'));
        expect(request.followRedirects, isFalse);
        if (request.url.host == 'v4.gh-proxy.org') {
          return http.Response(_signed(_payload()), 200);
        }
        throw http.ClientException('offline');
      }),
    );
    addTearDown(service.close);
    expect((await service.fetchLatest()).versionCode, 12);
    expect(
      calls,
      containsAll([
        'raw.githubusercontent.com',
        'cdn.jsdelivr.net',
        '/AR-HX/WeiClass/main/official/signed-version.json',
        '/gh/AR-HX/WeiClass@main/official/signed-version.json',
        'v4.gh-proxy.org',
      ]),
    );
  });

  test(
    'chooses newest verified source; rejects tampered or stale data',
    () async {
      final cached = UpdateInfo.fromJson(_payload());
      final service = UpdateService(
        verifyManifest: (payload, signature) async => signature.first == 7,
        client: MockClient(
          (request) async => switch (request.url.host) {
            'raw.githubusercontent.com' => http.Response(
              _signed(_payload(code: 11)),
              200,
            ),
            'cdn.jsdelivr.net' => http.Response(
              _signed(_payload(code: 100), good: false),
              200,
            ),
            'v4.gh-proxy.org' => http.Response(
              _signed(_payload(code: 14, versionName: '1.0.4')),
              200,
            ),
            'gh-proxy.org' => http.Response(
              _signed({..._payload(), 'size': 3456}),
              200,
            ),
            _ => http.Response(
              'redirect',
              302,
              headers: {'location': 'https://example.invalid'},
            ),
          },
        ),
      );
      addTearDown(service.close);
      expect((await service.fetchLatest(cached: cached)).versionCode, 14);
      await expectLater(
        service.fetchLatest(minimumCode: 15),
        throwsA(isA<UpdateException>()),
      );
    },
  );

  test('fails closed for unsigned metadata or invalid size', () async {
    for (final value in [null, 0, -5, 4.3, 1 << 40]) {
      expect(
        () => UpdateInfo.fromJson({..._payload(), 'size': value}),
        throwsA(isA<UpdateException>()),
      );
    }
    final service = UpdateService(
      verifyManifest: (_, _) async => false,
      client: MockClient((_) async => http.Response(_signed(_payload()), 200)),
    );
    addTearDown(service.close);
    await expectLater(service.fetchLatest(), throwsA(isA<UpdateException>()));
  });

  testWidgets(
    'automatic check ignores old disabled setting and downloads only on tap',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'update.automatic': false,
        'update.skipped': 12,
      });
      const channel = MethodChannel('newclass/native');
      final messenger = tester.binding.defaultBinaryMessenger;
      Map<String, dynamic>? task;
      var starts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'verifyUpdateManifest':
            return true;
          case 'appVersion':
            return {'code': 10, 'name': '1.0.0'};
          case 'updateStatus':
            return task;
          case 'startUpdate':
            starts++;
            expect(call.arguments['apk'], 'WeiClass-1.0.2.apk');
            expect(call.arguments['route'], '');
            expect(call.arguments['sha256'], 'a' * 64);
            task = {..._payload(), 'state': 'queued'};
            return null;
          default:
            fail('unexpected method');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final check = http.runWithClient(
        () => checkAutomaticUpdate(tester.element(find.byType(Scaffold))),
        () => MockClient((_) async => http.Response(_signed(_payload()), 200)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Automated build'), findsOneWidget);
      expect(starts, 0);
      expect(find.text('暂不更新'), findsOneWidget);
      await tester.tap(find.text('下载更新'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      await tester.tap(find.text('后台下载'));
      await tester.pumpAndSettle();
      await check;
    },
  );

  testWidgets(
    'same version name newer build prompts after failed check or background defer',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('newclass/native');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'appVersion') {
          return {'code': 51, 'name': '1.8.9-test.5'};
        }
        if (call.method == 'verifyUpdateManifest') return true;
        if (call.method == 'updateStatus') {
          throw PlatformException(code: 'stale', message: 'old job');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      final failedResult = await tester.runAsync(
        () => http.runWithClient(
          () => checkAutomaticUpdate(context),
          () => MockClient((_) async => http.Response('offline', 503)),
        ),
      );
      expect(failedResult, AutomaticUpdateResult.failed);
      final payload = _payload(code: 52, versionName: '1.8.9', notes: '正式版 52');
      http.Client client() =>
          MockClient((_) async => http.Response(_signed(payload), 200));
      final deferred = await tester.runAsync(
        () => http.runWithClient(
          () => checkAutomaticUpdate(context, canPresent: () => false),
          client,
        ),
      );
      await tester.pumpAndSettle();
      expect(deferred, AutomaticUpdateResult.deferred);
      expect(find.text('下载更新'), findsNothing);
      final check = http.runWithClient(
        () => checkAutomaticUpdate(context, canPresent: () => true),
        client,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('正式版 52'), findsOneWidget);
      await tester.tap(find.text('暂不更新'));
      await tester.pumpAndSettle();
      expect(await check, AutomaticUpdateResult.checked);
    },
  );

  testWidgets('update logs available offline and no disable switch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'update.automatic': false});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: UpdatePreferences())),
    );
    await tester.pumpAndSettle();
    expect(find.text('自动检查更新'), findsNothing);
    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1.8.11'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('1.8.9'), 250,
        scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('1.8.9'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  test(
    'reads verified metadata from public Gitee API without credentials',
    () async {
      final info = {..._payload(), 'giteeRepository': 'owner/weiclass'};
      final service = UpdateService(
        giteeRepository: 'owner/weiclass',
        verifyManifest: (_, _) async => true,
        client: MockClient((request) async {
          if (request.url.host != 'gitee.com') {
            throw http.ClientException('github offline');
          }
          expect(
            request.url.path,
            '/api/v5/repos/owner/weiclass/contents/official/signed-version.json',
          );
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'type': 'file',
              'encoding': 'base64',
              'content': base64Encode(utf8.encode(_signed(info))),
            }),
            200,
          );
        }),
      );
      addTearDown(service.close);
      expect((await service.fetchLatest()).giteeRepository, 'owner/weiclass');
    },
  );

  test('full history survives cache and differential view', () {
    final info = UpdateInfo.fromJson({
      ..._payload(),
      'history': [
        {'versionName': '1.0.1', 'notes': 'prior'},
        {'versionName': '1.0.0', 'notes': 'original'},
        {'versionName': '1.0.1', 'notes': 'duplicate'},
      ],
    });
    final view = UpdateInfo.fromJson(info.toJson()).forUpgradeFrom('1.0.0');
    expect(view.notes, isNot(contains('original')));
    expect(view.fullHistory, contains('original'));
    expect(view.fullHistory, isNot(contains('duplicate')));
    expect('Automated build'.allMatches(view.fullHistory), hasLength(1));
  });

  test(
    'skip is per build, automatic and route choices persist separately',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await UpdateSettings.load();
      expect(settings.shouldPrompt(12), isTrue);
      await settings.skip(12);
      await settings.select(UpdateRoute.cdn);
      expect(settings.shouldPrompt(12), isFalse);
      expect(settings.shouldPrompt(13), isTrue);
      await settings.setAutomatic(false);
      final restored = await UpdateSettings.load();
      expect(restored.shouldPrompt(13), isFalse);
      expect(restored.route, UpdateRoute.cdn);
      await restored.skip(null);
      await restored.setAutomatic(true);
      expect(restored.shouldPrompt(12), isTrue);
    },
  );

  test('restored task computes progress and time from native snapshot', () {
    final task = UpdateDownload.fromMap({
      ..._payload(),
      'state': 'downloading',
      'received': 42 << 20,
      'speed': 2 << 20,
    });
    expect(task.active, isTrue);
    expect(task.progress, .5);
    expect(task.remainingSeconds, 21);
  });

  testWidgets(
    'background, resume, cancel and retry retain the official release source',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'update.route': 'v6.gh-proxy.org',
        'whvc.update.release.v2': jsonEncode(_payload()),
      });
      const channel = MethodChannel('newclass/native');
      var state = 'downloading';
      var starts = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'appVersion':
            return {'code': 10, 'name': '1.0.0'};
          case 'updateStatus':
            return {
              ..._payload(),
              'host': 'github.com',
              'state': state,
              'received': 42 << 20,
              'speed': 2 << 20,
            };
          case 'cancelUpdate':
            state = 'cancelled';
            return null;
          case 'startUpdate':
            starts++;
            expect(call.arguments['route'], '');
            expect(call.arguments['sha256'], 'a' * 64);
            state = 'queued';
            return null;
          default:
            fail('Unexpected ${call.method}');
        }
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: UpdatePreferences())),
      );
      await tester.pumpAndSettle();
      Future<void> open() =>
          openUpdateCenter(tester.element(find.byType(UpdatePreferences)));
      var dialog = open();
      await tester.pumpAndSettle();
      expect(find.textContaining('2.0 MB/s'), findsOneWidget);
      expect(find.textContaining('21 秒'), findsOneWidget);
      await tester.tap(find.text('后台下载'));
      await tester.pumpAndSettle();
      await dialog;
      expect(state, 'downloading');
      dialog = open();
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消下载'));
      await tester.pumpAndSettle();
      expect(state, 'cancelled');
      await tester.tap(find.text('重试下载'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(find.textContaining('等待网络或系统调度'), findsOneWidget);
      await tester.tap(find.text('后台下载'));
      await tester.pumpAndSettle();
      await dialog;
    },
  );

  testWidgets(
    'launch, cancellation and retry require installed version evidence',
    (tester) async {
      final task = {..._payload(), 'state': 'ready', 'received': 84 << 20};
      final calls = <String>[];
      var code = 10;
      await _showTask(tester, task, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'installApk':
            expect(call.arguments['sha256'], task['sha256']);
            return null;
          case 'appVersion':
            return {'code': code, 'name': code == 12 ? '1.0.2' : '1.0.0'};
          case 'updateStatus':
            return code == 12 ? null : task;
          default:
            fail('Unexpected ${call.method}');
        }
      });
      await tester.tap(find.text('立即安装'));
      await tester.pumpAndSettle();
      expect(calls, ['installApk']);
      expect(find.text('更新已完成'), findsNothing);
      expect(find.textContaining('返回后将检查安装结果'), findsOneWidget);
      await _resume(tester);
      expect(calls, ['installApk', 'appVersion', 'updateStatus']);
      expect(find.textContaining('安装未完成或已取消'), findsOneWidget);
      await tester.tap(find.text('重试安装'));
      await tester.pumpAndSettle();
      code = 12;
      await _resume(tester);
      expect(find.text('更新已完成'), findsOneWidget);
      expect(find.text('重试安装'), findsNothing);
      expect(calls.where((name) => name == 'installApk'), hasLength(2));
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('restored attempt and permission settings never auto-install', (
    tester,
  ) async {
    final task = {..._payload(), 'state': 'ready', 'installAttempted': true};
    var launches = 0;
    await _showTask(tester, task, (call) async {
      if (call.method == 'updateStatus') return task;
      if (call.method == 'installApk') {
        launches++;
        throw PlatformException(code: 'permission', message: '请允许安装此来源的应用');
      }
      fail('Unexpected ${call.method}');
    });
    expect(launches, 0);
    await tester.tap(find.text('重试安装'));
    await tester.pumpAndSettle();
    await _resume(tester);
    expect(launches, 1);
    expect(find.text('请允许安装此来源的应用'), findsOneWidget);
    expect(find.text('重试安装'), findsOneWidget);
    expect(find.text('更新已完成'), findsNothing);
    await tester.tap(find.text('暂不更新'));
    await tester.pumpAndSettle();
  });

  testWidgets('missing job alone never confirms installation', (tester) async {
    await _showTask(tester, {..._payload(), 'state': 'ready'}, (call) async {
      if (call.method == 'appVersion') return {'code': 10, 'name': '1.0.0'};
      return null;
    });
    await tester.tap(find.text('立即安装'));
    await tester.pumpAndSettle();
    await _resume(tester);
    expect(find.text('更新已完成'), findsNothing);
    expect(find.text('重试下载'), findsOneWidget);
    await tester.tap(find.text('暂不更新'));
    await tester.pumpAndSettle();
  });

  testWidgets('unreadable signatures allow only explicit fixed-site fallback', (
    tester,
  ) async {
    final task = {
      ..._payload(notes: 'https://example.invalid/untrusted.apk'),
      'state': 'failed',
      'archiveError': 'SIGNERS_UNAVAILABLE',
      'error': '无法读取签名',
    };
    final calls = <String>[];
    await _showTask(tester, task, (call) async {
      calls.add(call.method);
      if (call.method == 'openUpdateWebsite') {
        expect(call.arguments, isNull);
        return null;
      }
      if (call.method == 'appVersion') return {'code': 13, 'name': '1.0.3'};
      if (call.method == 'updateStatus') return null;
      fail('Unexpected ${call.method}');
    });
    expect(calls, isEmpty);
    expect(find.text('立即安装'), findsNothing);
    await tester.tap(find.text('浏览器备用下载'));
    await tester.pumpAndSettle();
    expect(calls, ['openUpdateWebsite']);
    expect(find.text('更新已完成'), findsNothing);
    await _resume(tester);
    expect(find.text('更新已完成'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'offline metadata failure offers a browser action without a task',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('newclass/native');
      final messenger = tester.binding.defaultBinaryMessenger;
      var launches = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'updateStatus') return null;
        if (call.method == 'appVersion') return {'code': 10, 'name': '1.0.0'};
        if (call.method == 'openUpdateWebsite') {
          launches++;
          expect(call.arguments, isNull);
          throw PlatformException(code: 'browser', message: '无法打开官网');
        }
        fail('Unexpected ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final check = http.runWithClient(
        () => openUpdateCenter(tester.element(find.byType(Scaffold))),
        () => MockClient((_) async => throw http.ClientException('offline')),
      );
      await tester.pumpAndSettle();
      expect(find.text('备用下载'), findsOneWidget);
      await check;
      expect(launches, 0);
      await tester.tap(find.text('备用下载'));
      await tester.pumpAndSettle();
      expect(launches, 1);
      expect(find.text('无法打开官网'), findsOneWidget);
    },
  );

  testWidgets(
    'install-time signer conflict replaces the previously ready task',
    (tester) async {
      final task = {..._payload(), 'state': 'ready'};
      await _showTask(tester, task, (call) async {
        if (call.method == 'installApk') {
          throw PlatformException(code: 'update', message: '安装已停止');
        }
        if (call.method == 'updateStatus') {
          return {
            ...task,
            'state': 'failed',
            'archiveError': 'SIGNERS_DIFFER',
            'error': '签名不同，勿卸载原应用',
          };
        }
        fail('Unexpected ${call.method}');
      });
      await tester.tap(find.text('立即安装'));
      await tester.pumpAndSettle();
      expect(find.text('签名不同，勿卸载原应用'), findsOneWidget);
      expect(find.text('重试安装'), findsNothing);
      expect(find.text('浏览器备用下载'), findsNothing);
      await tester.tap(find.text('暂不更新'));
      await tester.pumpAndSettle();
    },
  );

  for (final reason in ['SIGNERS_DIFFER', 'PACKAGE']) {
    testWidgets('$reason blocks install and browser fallback', (tester) async {
      await _showTask(tester, {
        ..._payload(),
        'state': 'failed',
        'archiveError': reason,
        'error': '已停止安装，勿卸载原应用',
      }, (call) async => fail('Unexpected ${call.method}'));
      expect(find.textContaining('勿卸载原应用'), findsOneWidget);
      expect(find.text('立即安装'), findsNothing);
      expect(find.text('重试下载'), findsNothing);
      expect(find.text('浏览器备用下载'), findsNothing);
      await tester.tap(find.text('暂不更新'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('update center opens offline and never installs unprompted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'update.automatic': false,
      'update.skipped': 12,
      'whvc.update.release.v2': jsonEncode(_payload()),
    });
    final calls = <String>[];
    const channel = MethodChannel('newclass/native');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return switch (call.method) {
        'appVersion' => {'code': 10, 'name': '1.0.0'},
        'updateStatus' => {
          ..._payload(),
          'state': 'ready',
          'received': 84 << 20,
        },
        _ => null,
      };
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: UpdatePreferences())),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(UpdatePreferences));
    if (!context.mounted) fail('Missing settings');
    final dialog = openUpdateCenter(context);
    await tester.pumpAndSettle();
    expect(find.text('立即安装'), findsOneWidget);
    expect(calls, isNot(contains('installApk')));
    await tester.tap(find.text('立即安装'));
    await tester.pumpAndSettle();
    expect(calls, contains('installApk'));
    await tester.tap(find.text('暂不更新'));
    await tester.pumpAndSettle();
    await dialog;
  });
}
