import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/core/models.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/display_preferences.dart';
import 'package:infobox/core/security/crypto.dart';
import 'package:infobox/core/storage/vault_store.dart';
import 'package:infobox/core/notifications/reminders.dart';
import 'package:infobox/core/backup/backup.dart';
import 'package:infobox/features/entries/fields.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'AES-GCM uses unique nonces and rejects tampering and wrong keys',
    () async {
      final key = randomBytes(32), data = randomBytes(100);
      final cipher = VaultCipher();
      final a = await cipher.encrypt(data, key),
          b = await cipher.encrypt(data, key);
      expect(a, isNot(equals(b)));
      expect(await cipher.decrypt(a, key), data);
      a[20] ^= 1;
      await expectLater(cipher.decrypt(a, key), throwsA(anything));
      await expectLater(cipher.decrypt(b, randomBytes(32)), throwsA(anything));
    },
  );
  test('disk persistence encrypts fields and private originals; independent device key', () async {
    final dir = await Directory.systemTemp.createTemp('infobox-test-');
    addTearDown(() => dir.delete(recursive: true));
    final key = randomBytes(32);
    // Generated at runtime; no card number or key is stored in source control.
    final number = List.generate(16, (i) => (i % 10).toString()).join();
    final imageId = uuid.v4();
    final original = Uint8List.fromList(utf8.encode('PRIVATE-IMAGE-CONTENT'));
    final entry = VaultEntry.create(EntryKind.card, {
      'name': 'Fictional',
      'number': number,
      'cvv': List.filled(3, '0').join(),
    }).edit(imageId: imageId);
    final store = VaultStore(DiskVaultFiles(dir));
    await store.save(Vault(entries: [entry], assets: {imageId: original}), key);
    final raw = await dir
        .list()
        .where((f) => f is File)
        .cast<File>()
        .first
        .then((f) => f.readAsBytes());
    final text = latin1.decode(raw);
    expect(text.contains(number), false);
    expect(text.contains('PRIVATE-IMAGE-CONTENT'), false);
    final restored = await VaultStore(DiskVaultFiles(dir)).load(key);
    expect(restored.active.single.value('number'), number);
    expect(restored.assets[imageId], original);
    await expectLater(
      VaultStore(DiskVaultFiles(dir)).load(randomBytes(32)),
      throwsFormatException,
    );
  });
  test('interrupted writes recover last committed snapshot; both corrupt fail closed', () async {
    final files = MemoryFiles(),
        key = randomBytes(32),
        store = VaultStore(MemoryFiles());
    final actual = VaultStore(files);
    await actual.save(Vault(), key);
    files.failWrite = true;
    await expectLater(
      actual.save(
        Vault(
          entries: [
            VaultEntry.create(EntryKind.email, {
              'address': 'fictional@example.invalid',
            }),
          ],
        ),
        key,
      ),
      throwsStateError,
    );
    final reopened = VaultStore(files);
    expect((await reopened.load(key)).entries, isEmpty);
    expect(reopened.recovered, true);
    files.slots[1] = Uint8List(2);
    await expectLater(store.files.write(0, Uint8List(2)), completes);
    await expectLater(VaultStore(files).load(key), throwsFormatException);
  });
  test(
    'calendar calculations handle leap days, month ends and manual deadlines',
    () {
      final auto = VaultEntry.create(EntryKind.phone, {
        'lastAction': '2028-02-28',
        'cycle': '2',
        'deadlineMode': 'auto',
      });
      expect(dateText(auto.deadline), '2028-03-01');
      expect(
        dateText(addCalendarDays(DateTime(2026, 12, 31), 1)),
        '2027-01-01',
      );
      expect(parseDate('2026-02-30'), isNull);
      expect(
        auto.edit(fields: {'deadline': '2027-01-01'}).deadline,
        DateTime(2027),
      );
      expect(
        calendarDaysUntil(DateTime(2028, 3, 1), DateTime(2028, 2, 28, 23, 59)),
        2,
      );
    },
  );
  test('reminders use local wall clock, deduplicate offsets and omit past/deleted/off', () {
    final e = VaultEntry.create(EntryKind.phone, {'deadline': '2027-03-31'});
    final v = Vault(
      entries: [e, e.edit(deleted: true)],
      reminderDays: [30, 7, 1, 1],
      reminderHour: 8,
      reminderMinute: 45,
    );
    final plan = planReminders(v, DateTime(2027, 3, 20));
    expect(plan.map((e) => dateText(e.date)), ['2027-03-24', '2027-03-30']);
    expect(plan.every((e) => e.date.hour == 8 && e.date.minute == 45), true);
    expect(
      planReminders(
        Vault(
          entries: [
            e.edit(fields: {'deadline': '2027-03-31', 'reminders': 'off'}),
          ],
        ),
        DateTime(2027),
      ),
      isEmpty,
    );
  });
  test('merge detects descendants, ancestors, concurrent edits and deletion conflicts', () {
    final base = VaultEntry.create(EntryKind.email, {
      'address': 'fictional@example.invalid',
    });
    final left = base.edit(fields: {'name': 'Local'}),
        right = base.edit(fields: {'name': 'Remote'});
    expect(
      previewMerge(
        Vault(entries: [base]),
        Vault(entries: [left]),
      ).single.action,
      MergeAction.update,
    );
    expect(
      previewMerge(
        Vault(entries: [left]),
        Vault(entries: [base]),
      ).single.action,
      MergeAction.unchanged,
    );
    final local = Vault(entries: [left]), incoming = Vault(entries: [right]);
    expect(previewMerge(local, incoming).single.action, MergeAction.conflict);
    final chosen = mergeVaults(local, incoming, {base.id});
    expect(chosen.active.single.title, 'Remote');
    expect(previewMerge(chosen, incoming).single.action, MergeAction.unchanged);
    expect(mergeVaults(local, incoming, {}).active.single.title, 'Local');
    final deleted = base.edit(deleted: true);
    expect(
      previewMerge(local, Vault(entries: [deleted])).single.action,
      MergeAction.conflict,
    );
    expect(
      mergeVaults(Vault(entries: [base]), Vault(entries: [deleted]), {}).active,
      isEmpty,
    );
  });
  test('same revision with different payload becomes conflict; asset collision fails', () {
    final e = VaultEntry.create(EntryKind.email, {'name': 'A'});
    final j = e.toJson();
    j['fields'] = {'name': 'B'};
    expect(
      previewMerge(
        Vault(entries: [e]),
        Vault(entries: [VaultEntry.fromJson(j)]),
      ).single.action,
      MergeAction.conflict,
    );
    expect(
      () => mergeVaults(
        Vault(
          assets: {
            'x': Uint8List.fromList([1]),
          },
        ),
        Vault(
          assets: {
            'x': Uint8List.fromList([2]),
          },
        ),
        {},
      ),
      throwsFormatException,
    );
  });
  test(
    'manual entry order survives edits, appends, deletion and merge',
    () async {
      final c = testController();
      await c.unlock();
      final first = VaultEntry.create(EntryKind.phone, {
        'deadline': '2030-02-01',
      });
      final second = VaultEntry.create(EntryKind.phone, {
        'deadline': '2030-01-01',
      });
      final third = VaultEntry.create(EntryKind.phone, {
        'deadline': '2029-01-01',
      });
      final email = VaultEntry.create(EntryKind.email, {});
      await c.commit(Vault(entries: [first, second, email]));
      Iterable<String> phones({bool all = false}) => c.vault!
          .orderedEntries(kind: all ? null : EntryKind.phone)
          .where((e) => e.kind == EntryKind.phone)
          .map((e) => e.id);
      expect(phones(), [second.id, first.id]);
      final reminders = c.reminders as TestReminders;
      final scheduled = reminders.last;
      await c.setEntryOrder(EntryKind.phone, [first.id, second.id]);
      expect(reminders.last, same(scheduled));
      expect(phones(), [first.id, second.id]);
      await c.saveEntry(second.edit(fields: {'deadline': '2028-02-01'}));
      await c.saveEntry(third);
      expect(phones(all: true), [first.id, second.id, third.id]);
      c.lock();
      await c.unlock();
      expect(phones(), [first.id, second.id, third.id]);
      final local = c.vault!;
      final incoming = local.copy(
        entryOrder: {
          EntryKind.phone: [third.id, second.id, first.id],
          EntryKind.email: [email.id],
        },
      );
      expect(
        mergeVaults(Vault(), incoming, {}).entryOrder,
        incoming.entryOrder,
      );
      expect(mergeVaults(local, incoming, {}).entryOrder, {
        EntryKind.phone: [first.id, second.id, third.id],
        EntryKind.email: [email.id],
      });
      await c.saveEntry(first.edit(deleted: true));
      expect(c.vault!.entryOrder[EntryKind.phone], [second.id, third.id]);
      await c.setEntryOrder(EntryKind.phone, null);
      expect(phones(), [second.id, third.id]);
      expect(c.vault!.entryOrder, isEmpty);
      await expectLater(
        c.setEntryOrder(EntryKind.phone, [email.id, third.id]),
        throwsStateError,
      );
    },
  );
  test('schema rejects duplicate UUIDs, dangling images, invalid settings and future version', () {
    final e = VaultEntry.create(EntryKind.email, {'name': 'A'});
    expect(
      () => Vault.fromJson(Vault(entries: [e, e]).toJson()),
      throwsFormatException,
    );
    expect(
      () =>
          Vault.fromJson(Vault(entries: [e.edit(imageId: uuid.v4())]).toJson()),
      throwsFormatException,
    );
    expect(
      () => Vault.fromJson(Vault(reminderHour: 25).toJson()),
      throwsFormatException,
    );
    final j = Vault().toJson();
    j['version'] = 99;
    expect(() => Vault.fromJson(j), throwsFormatException);
  });
  test('complete keep-alive updates date and reschedules; manual date is cleared without cycle', () async {
    final c = testController();
    await c.unlock();
    final e = VaultEntry.create(EntryKind.phone, {
      'cycle': '90',
      'deadline': '2027-01-01',
    });
    await c.saveEntry(e);
    await c.completePhone(e);
    expect(
      dateText(c.vault!.active.single.deadline),
      dateText(addCalendarDays(DateTime.now(), 90)),
    );
    expect(
      (c.reminders as TestReminders).last!.entries.single.revision,
      c.vault!.entries.single.revision,
    );
    await c.completePhone(e.edit(fields: {'deadline': '2027-01-01'}));
    expect(c.vault!.active.single.deadline, isNull);
    c.lock();
    expect(c.vault, isNull);
    await c.unlock();
    expect(c.vault!.active.length, 1);
  });
  test('field validation rejects invalid dates, malformed addresses and missing auto cycle', () {
    expect(
      validateFields(EntryKind.email, {'address': 'bad', 'provider': 'Test'}),
      isNotNull,
    );
    expect(
      validateFields(EntryKind.phone, {
        'number': '+0000000',
        'country': 'Test',
        'carrier': 'Test',
        'deadlineMode': 'auto',
      }),
      isNotNull,
    );
    expect(
      validateFields(EntryKind.email, {
        'address': 'fictional@example.invalid',
        'provider': 'Test',
      }),
      isNull,
    );
  });
  group('production .itvault KDF and authenticated envelope', () {
    late Uint8List bytes;
    late Vault source;
    // Fictional test passphrase, never used as a device key.
    const password = 'test-only-fictional-passphrase';
    setUpAll(() async {
      final card = VaultEntry.create(EntryKind.card, {
        'name': 'Fictional',
        'cardDesign': const CardDesign(finish: CardFinish.metal).encode(),
      }).edit(imageId: uuid.v4(), cropX: 0.4, cropY: -0.25, zoom: 1.8);
      final phone = VaultEntry.create(EntryKind.phone, {
        'name': 'Fictional',
      }).edit(imageId: uuid.v4());
      final email = VaultEntry.create(EntryKind.email, {
        'address': 'fictional@example.invalid',
      }).edit(imageId: uuid.v4(), links: [phone.id]);
      final entries = [card, email, phone];
      source = Vault(
        entries: entries,
        display: const DisplayPreferences(
          startPage: HomeCategory.card,
          cardGrouping: CardGrouping.packs,
          cardStack: CardStackStyle.fan,
        ),
        cardPacks: [
          CardPack(id: uuid.v4(), name: 'Travel', cards: [card.id]),
        ],
        entryOrder: {
          EntryKind.card: [card.id],
        },
        assets: {
          for (final e in entries)
            e.imageId!: img.encodePng(
              img.Image(width: 8 + e.kind.index, height: 8),
            ),
        },
      );
      bytes = await BackupCodec().encode(source, password);
    });
    test(
      'round trip preserves UUID, relationships and original assets',
      () async {
        final restored = await BackupCodec().decode(bytes, password);
        expect(restored.toJson(), source.toJson());
        final envelope = latin1.decode(bytes);
        expect(envelope, isNot(contains('fictional@example.invalid')));
        for (final image in source.assets.values) {
          expect(envelope, isNot(contains(base64Encode(image))));
        }
        final local = Vault(entries: [VaultEntry.create(EntryKind.email, {})]);
        final merged = mergeVaults(local, restored, {});
        expect(merged.active.length, 4);
        expect(merged.assets, source.assets);
        expect(
          merged.cardPacks.single.toJson(),
          source.cardPacks.single.toJson(),
        );
        expect(merged.display.startPage, HomeCategory.all);
        // Re-save the restored backup with a fresh, independent device key.
        final files = MemoryFiles(), deviceKey = randomBytes(32);
        await VaultStore(files).save(restored, deviceKey);
        final reopened = await VaultStore(files).load(deviceKey);
        expect(reopened.toJson(), source.copy(generation: 1).toJson());
      },
    );
    test('wrong password fails without altering source', () async {
      await expectLater(
        BackupCodec().decode(bytes, 'wrong'),
        throwsA(anything),
      );
      expect(source.active.length, 3);
    });
    test('tampered ciphertext rejected', () async {
      final bad = Uint8List.fromList(bytes);
      bad[bad.length - 17] ^= 1;
      await expectLater(BackupCodec().decode(bad, password), throwsA(anything));
    });
    test(
      'truncation, unsupported profile and weak export password rejected',
      () async {
        await expectLater(
          BackupCodec().decode(
            Uint8List.fromList(bytes.take(15).toList()),
            password,
          ),
          throwsFormatException,
        );
        final bad = Uint8List.fromList(bytes);
        bad[3] = 50;
        await expectLater(
          BackupCodec().decode(bad, password),
          throwsFormatException,
        );
        await expectLater(
          BackupCodec().encode(source, 'short'),
          throwsFormatException,
        );
      },
    );
  });
}
