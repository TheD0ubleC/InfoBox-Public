import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class AccessPreferences {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureAccessPreferences implements AccessPreferences {
  // Keep the previous key so existing auto-unlock preferences can be migrated.
  static const _name = 'infobox.access.v1';
  final _storage = const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.passcode,
      synchronizable: false,
    ),
  );
  @override
  Future<String?> read() => _storage.read(key: _name);
  @override
  Future<void> write(String value) => _storage.write(key: _name, value: value);
}

/// Only device preferences remain. iPhone passwords never enter Dart or storage.
class AccessSettings {
  AccessSettings(this.preferences);
  final AccessPreferences preferences;
  Future<void>? _loading;
  bool automatic = true;
  static const lockDelays = {
    0: '立即',
    30: '30 秒',
    60: '1 分钟',
    300: '5 分钟',
    -1: '不锁定',
  };
  int lockAfterSeconds = 0;
  bool _needsMigration = false;

  Future<void> initialize() => _loading ??= _load();
  Future<void> _load() async {
    final value = await preferences.read();
    if (value == null) return;
    if (value.length > 4096) throw const FormatException('解锁设置无效');
    final j = jsonDecode(value) as Map<String, dynamic>;
    if (![1, 2].contains(j['version']) || j['automatic'] is! bool) {
      throw const FormatException('解锁设置无效');
    }
    automatic = j['automatic'] as bool;
    final delay = j['lockAfterSeconds'] as int? ?? 0;
    if (!lockDelays.containsKey(delay)) throw const FormatException('锁定设置无效');
    lockAfterSeconds = delay;
    _needsMigration = j['version'] == 1 || j.containsKey('password');
  }

  Future<void> _save(bool value, {int? delay}) async {
    final seconds = delay ?? lockAfterSeconds;
    await preferences.write(
      jsonEncode({
        'version': 2,
        'automatic': value,
        'lockAfterSeconds': seconds,
      }),
    );
    automatic = value;
    lockAfterSeconds = seconds;
    _needsMigration = false;
  }

  Future<void> setAutomatic(bool value) async {
    await initialize();
    await _save(value);
  }

  Future<void> setLockDelay(int seconds) async {
    if (!lockDelays.containsKey(seconds)) {
      throw ArgumentError('Unsupported lock interval');
    }
    await initialize();
    await _save(automatic, delay: seconds);
  }

  Future<void> afterSystemUnlock() async {
    await initialize();
    // Retire the old App-password key wrapper only after the original device
    // key has successfully authenticated and decrypted the unchanged vault.
    if (_needsMigration) await _save(automatic);
  }
}
