import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/app/controller.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/backup/backup.dart';
import 'package:infobox/core/security/crypto.dart';
import 'package:infobox/core/storage/vault_store.dart';

import 'support.dart';

class DelayedSecurity extends TestSecurity {
  final ready = Completer<Uint8List>();
  @override
  Future<Uint8List> unlockKey() => ready.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('invalid snapshots rejected before touching persisted slots', () async {
    final files = MemoryFiles(), key = randomBytes(32);
    final store = VaultStore(files);
    await store.save(Vault(), key);
    final before = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
    await expectLater(
      store.save(Vault(reminderHour: 25), key),
      throwsFormatException,
    );
    expect(files.slots, before);
  });
  test('lock during asynchronous unlock cannot restore a session', () async {
    final security = DelayedSecurity();
    final c = VaultController(
      VaultStore(MemoryFiles()),
      security,
      TestReminders(),
    );
    final unlocking = c.unlock();
    c.lock();
    security.ready.complete(Uint8List.fromList(security.key));
    await unlocking;
    expect(c.unlocked, false);
  });
  test(
    'failed write leaves session and scheduled reminder snapshot unchanged',
    () async {
      final files = MemoryFiles();
      final reminders = TestReminders();
      final c = VaultController(VaultStore(files), TestSecurity(), reminders);
      await c.unlock();
      final before = c.vault;
      final scheduled = reminders.last;
      files.failWrite = true;
      await expectLater(
        c.saveEntry(
          VaultEntry.create(EntryKind.email, {
            'address': 'fictional@example.invalid',
          }),
        ),
        throwsStateError,
      );
      expect(identical(before, c.vault), true);
      expect(identical(scheduled, reminders.last), true);
    },
  );
  test('backup restore uses independent device key, and import failure preserves files', () async {
    final source = Vault(
      entries: [
        VaultEntry.create(EntryKind.email, {
          'address': 'fictional@example.invalid',
        }),
      ],
    );
    const password = 'fictional-test-passphrase-only';
    final bytes = await BackupCodec().encode(source, password);
    final restored = await BackupCodec().decode(bytes, password);
    final deviceA = randomBytes(32), deviceB = randomBytes(32);
    final files = MemoryFiles();
    await VaultStore(files).save(restored, deviceB);
    expect(
      (await VaultStore(files).load(deviceB)).active.map((e) => e.id),
      source.active.map((e) => e.id),
    );
    await expectLater(VaultStore(files).load(deviceA), throwsFormatException);
    final before = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
    await expectLater(BackupCodec().decode(bytes, 'wrong'), throwsA(anything));
    expect(files.slots, before);
  });
  test('hostile KDF parameters rejected before key derivation', () async {
    final h = utf8.encode(
      jsonEncode({
        'format': 'InfoBox.itvault',
        'version': 1,
        'kdf': 'argon2id',
        'memoryKiB': 1 << 30,
        'iterations': 3,
        'parallelism': 1,
        'cipher': 'AES-256-GCM',
      }),
    );
    final length = ByteData(4)..setUint32(0, h.length);
    final hostile = Uint8List.fromList([
      ...utf8.encode('ITV1'),
      ...length.buffer.asUint8List(),
      ...h,
      ...List.filled(28, 0),
    ]);
    await expectLater(
      BackupCodec().decode(hostile, 'anything'),
      throwsFormatException,
    );
  });
}
