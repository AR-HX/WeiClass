import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/storage/schedule_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('迁移课表、修改、历史和调课缓存，重复执行不会再次加密', () async {
    final cipher = ScheduleCipher(ScheduleCipher.randomBytes(32));
    const fields = [
      'cache.schedule',
      'schedule.edits.a',
      'schedule.archives.a',
    ];
    const changes = 'schedule.changes.a';
    final sealed = cipher.seal(changes, 'old');
    SharedPreferences.setMockInitialValues({
      for (final key in fields) key: 'C205',
      changes: <String>[sealed, 'C206'],
      'other': 'untouched',
    });
    final prefs = await SharedPreferences.getInstance();
    await ScheduleVault.migrate(prefs, cipher);
    final snapshot = prefs.getString('cache.schedule');
    await ScheduleVault.migrate(prefs, cipher);
    await prefs.reload();
    expect(prefs.getString('cache.schedule'), snapshot);
    for (final key in fields) {
      expect(cipher.open(key, prefs.getString(key)!), 'C205');
    }
    final items = prefs.getStringList(changes)!;
    expect(items.first, sealed);
    expect(cipher.open(changes, items.last), 'C206');
    expect(prefs.getString('other'), 'untouched');
  });
  test('课表密文使用独立随机数并拒绝篡改、错密钥和跨键替换', () {
    final cipher = ScheduleCipher(ScheduleCipher.randomBytes(32));
    const name = 'cache.schedule';
    const value = '教室 C205 示例课程';
    final encrypted = cipher.seal(name, value);
    expect(encrypted, isNot(contains('C205')));
    expect(cipher.seal(name, value), isNot(encrypted));
    expect(cipher.open(name, encrypted), value);
    expect(() => cipher.open('schedule.edits.1', encrypted), throwsA(anything));
    expect(
      () => cipher.open(
        name,
        encrypted.replaceRange(8, 9, encrypted[8] == 'A' ? 'B' : 'A'),
      ),
      throwsA(anything),
    );
    expect(
      () => ScheduleCipher(Uint8List(32)).open(name, encrypted),
      throwsA(anything),
    );
    expect(() => cipher.open(name, value), throwsFormatException);
  });
}
