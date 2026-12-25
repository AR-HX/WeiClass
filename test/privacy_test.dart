import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/core/privacy_consent.dart';
import 'package:newclass/features/privacy/privacy_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;
  late int starts;
  late int exits;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    starts = exits = 0;
    rootBundle.evict('assets/privacy.txt');
    final bytes = File('assets/privacy.txt').readAsBytesSync();
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      return ByteData.sublistView(bytes);
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      return null;
    });
  });
  tearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
  tearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  Widget gate() => PrivacyGate(
    prefs: prefs,
    onAccept: () async {
      starts++;
    },
  );
  testWidgets('首次可离线查看全文，拒绝不启动服务', (t) async {
    await t.pumpWidget(gate());
    expect(starts, 0);
    await t.tap(find.text('阅读《隐私政策》'));
    await t.pumpAndSettle();
    expect(find.text('WeiClass 隐私政策'), findsOneWidget);
    expect(find.textContaining('3364268623@qq.com'), findsWidgets);
    expect(find.text('撤回同意'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('不同意并退出'));
    await t.pumpAndSettle();
    expect(exits, 1);
    expect(starts, 0);
    expect(hasConsent(prefs), isFalse);
  });
  testWidgets('版本变更重新确认，同意只启动一次并持久化', (t) async {
    await prefs.setString(consentKey, 'old');
    expect(hasConsent(prefs), isFalse);
    await t.pumpWidget(gate());
    await t.tap(find.text('同意并继续'));
    await t.pumpAndSettle();
    await prefs.reload();
    expect(starts, 1);
    expect(hasConsent(prefs), isTrue);
  });
  testWidgets('设置中可以取消撤回或确认撤回', (t) async {
    await prefs.setString(consentKey, policyVersion);
    await t.pumpWidget(const MaterialApp(home: PrivacyPage()));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('撤回同意'),
      450,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('撤回同意'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(hasConsent(prefs), isTrue);
    await t.tap(find.text('撤回同意'));
    await t.pumpAndSettle();
    await t.tap(find.text('撤回并退出'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(hasConsent(prefs), isFalse);
    expect(exits, 1);
  });
}
