import 'dart:typed_data';

import 'package:infobox/app/controller.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/notifications/reminders.dart';
import 'package:infobox/core/security/crypto.dart';
import 'package:infobox/core/security/platform_security.dart';
import 'package:infobox/core/storage/vault_store.dart';

class MemoryFiles implements VaultFiles {
  final slots = <int, Uint8List>{};
  bool failWrite = false;
  @override
  Future<Uint8List?> read(int slot) async => slots[slot];
  @override
  Future<void> write(int slot, Uint8List bytes) async {
    if (failWrite) {
      slots[slot] = Uint8List(3);
      throw StateError('injected write failure');
    }
    slots[slot] = bytes;
  }
}

class TestSecurity implements DeviceSecurity {
  final key = randomBytes(32);
  bool allowed = true;
  String? clipboard;
  @override
  bool get isSimulation => true;
  @override
  Future<Uint8List> unlockKey() async => Uint8List.fromList(key);
  @override
  Future<bool> authenticate() async => allowed;
  @override
  Future<DeviceAuthInfo> authenticationInfo() async => const DeviceAuthInfo();
  @override
  Future<void> cancelAuthentication() async {}
  @override
  Future<void> copy(String v) async {
    clipboard = v;
  }

  @override
  Future<void> clearClipboard() async {
    clipboard = null;
  }
}

class TestReminders implements ReminderService {
  Vault? last;
  @override
  Future<String> requestPermission() async => '未启用';
  @override
  Future<String> status() async => '未启用';
  @override
  Future<String> schedule(Vault vault) async {
    last = vault;
    return '未启用';
  }
}

VaultController testController() =>
    VaultController(VaultStore(MemoryFiles()), TestSecurity(), TestReminders());
