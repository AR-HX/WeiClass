import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cache_platform_stub.dart' if (dart.library.io) 'cache_platform_io.dart';

class ScheduleCipher {
  ScheduleCipher(this._key);
  final Uint8List _key;
  static final _rng = Random.secure();
  static Uint8List randomBytes(int length) =>
      Uint8List.fromList(List.generate(length, (_) => _rng.nextInt(256)));
  static const prefix = 'wc1:';

  Uint8List _process(
    bool encrypt,
    String name,
    Uint8List nonce,
    Uint8List input,
  ) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        encrypt,
        AEADParameters(KeyParameter(_key), 128, nonce, utf8.encode(name)),
      );
    return cipher.process(input);
  }

  String seal(String name, String value) {
    final nonce = randomBytes(12);
    return prefix +
        base64Encode([
          ...nonce,
          ..._process(true, name, nonce, utf8.encode(value)),
        ]);
  }

  String open(String name, String value) {
    if (!value.startsWith(prefix)) throw const FormatException('无效的缓存格式');
    final bytes = base64Decode(value.substring(prefix.length));
    if (bytes.length < 28) throw const FormatException('缓存不完整');
    return utf8.decode(
      _process(false, name, bytes.sublist(0, 12), bytes.sublist(12)),
    );
  }
}

class ScheduleVault {
  static ScheduleCipher? _cipher;
  static const _storage = FlutterSecureStorage();
  static const _id = 'weiclass_schedule_key_v1';
  static bool protects(String key) =>
      key == 'cache.schedule' ||
      key.startsWith('schedule.edits.') ||
      key.startsWith('schedule.archives.') ||
      key.startsWith('schedule.changes.');

  // Called under the same cross-isolate lock as schedule writes.
  static Future<void> prepare(SharedPreferences prefs) async {
    if (!androidCache || _cipher != null) return;
    var encoded = await _storage.read(key: _id);
    if (encoded == null) {
      encoded = base64Encode(ScheduleCipher.randomBytes(32));
      await _storage.write(key: _id, value: encoded);
      if (await _storage.read(key: _id) != encoded) {
        throw StateError('无法保存课表密钥');
      }
    }
    final cipher = ScheduleCipher(base64Decode(encoded));
    await migrate(prefs, cipher);
    _cipher = cipher;
  }

  static Future<void> migrate(
    SharedPreferences prefs,
    ScheduleCipher cipher,
  ) async {
    for (final key in prefs.getKeys().where(protects).toList()) {
      final value = prefs.get(key);
      bool legacy(String s) => !s.startsWith(ScheduleCipher.prefix);
      if (value is String && legacy(value)) {
        if (!await prefs.setString(key, cipher.seal(key, value))) {
          throw StateError('课表缓存迁移失败');
        }
      } else if (value is List) {
        final items = value.cast<String>();
        if (items.any(legacy) &&
            !await prefs.setStringList(key, [
              for (final s in items) legacy(s) ? cipher.seal(key, s) : s,
            ])) {
          throw StateError('调课记录迁移失败');
        }
      }
    }
  }

  static String seal(String key, String raw) =>
      androidCache && protects(key) ? _cipher!.seal(key, raw) : raw;
  static String open(String key, String raw) =>
      androidCache && protects(key) ? _cipher!.open(key, raw) : raw;
}
