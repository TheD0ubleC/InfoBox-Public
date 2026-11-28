import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/app/controller.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/security/access_settings.dart';
import 'package:infobox/core/security/platform_security.dart';
import 'package:infobox/core/storage/vault_store.dart';
import 'package:infobox/features/security/security_page.dart';
import 'package:infobox/main.dart';

import 'support.dart';

class MemoryPreferences implements AccessPreferences {
  String? data;
  bool fail = false;
  Completer<void>? writing, gate;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async {
    if (fail) throw StateError('injected write failure');
    writing?.complete();
    await gate?.future;
    data = value;
  }
}

// Test adapters exercise Flutter control flow, never Apple hardware.
class CountingSecurity extends TestSecurity {
  int unlocks = 0, verifications = 0;
  bool ios = false, rejectUnlock = false;
  Uint8List? returnedKey;
  Completer<void>? verificationStarted;
  Completer<bool>? verification;
  @override
  bool get isSimulation => !ios;
  @override
  Future<DeviceAuthInfo> authenticationInfo() async => ios
      ? const DeviceAuthInfo(label: 'Face ID', available: true, biometric: true)
      : const DeviceAuthInfo();
  @override
  Future<Uint8List> unlockKey() async {
    unlocks++;
    if (rejectUnlock) throw PlatformException(code: 'authentication_cancelled');
    return returnedKey = await super.unlockKey();
  }

  @override
  Future<bool> authenticate() async {
    verifications++;
    verificationStarted?.complete();
    return verification == null ? allowed : await verification!.future;
  }
}

String legacy({bool automatic = false}) => jsonEncode({
  'version': 1,
  'automatic': automatic,
  'password': {'box': 'legacy-encrypted-key-wrapper'},
  'failures': 5,
  'retryAt': 12345,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'InfoBox Sans',
    )..addFont(rootBundle.load('assets/fonts/NotoSansSC.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });
  test(
    'fresh settings persist only the automatic system verification preference',
    () async {
      final prefs = MemoryPreferences(),
          access = AccessSettings(MemoryPreferences());
      await access.initialize();
      expect(access.automatic, true);
      final saved = AccessSettings(prefs);
      await saved.setAutomatic(false);
      expect(jsonDecode(prefs.data!), {
        'version': 2,
        'automatic': false,
        'lockAfterSeconds': 0,
      });
      final restarted = AccessSettings(prefs);
      await restarted.initialize();
      expect(restarted.automatic, false);
    },
  );
  test(
    'legacy password envelope is retired only after successful system unlock',
    () async {
      final prefs = MemoryPreferences()..data = legacy();
      final before = prefs.data, access = AccessSettings(prefs);
      await access.initialize();
      expect(prefs.data, before);
      expect(access.automatic, false);
      await access.afterSystemUnlock();
      expect(jsonDecode(prefs.data!), {
        'version': 2,
        'automatic': false,
        'lockAfterSeconds': 0,
      });
      expect(prefs.data, isNot(contains('password')));
    },
  );
  test('cancelled authentication preserves preferences; successful migration leaves snapshots unchanged', () async {
    final prefs = MemoryPreferences()..data = legacy();
    final files = MemoryFiles(),
        security = CountingSecurity()..rejectUnlock = true;
    await VaultStore(files).save(
      Vault(
        entries: [
          VaultEntry.create(EntryKind.email, {
            'address': 'example@example.invalid',
          }),
        ],
      ),
      security.key,
    );
    final snapshots = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
    final c = VaultController(
      VaultStore(files),
      security,
      TestReminders(),
      access: AccessSettings(prefs),
    );
    final old = prefs.data;
    await c.unlock();
    expect(c.unlocked, false);
    expect(prefs.data, old);
    security.rejectUnlock = false;
    await c.unlock();
    expect(c.vault!.active.single.value('address'), 'example@example.invalid');
    expect(jsonDecode(prefs.data!), {
      'version': 2,
      'automatic': false,
      'lockAfterSeconds': 0,
    });
    expect(files.slots, snapshots);
    c.lock();
  });
  test('failed migration writes preserve the vault and previous settings for retry', () async {
    final prefs = MemoryPreferences()
      ..data = legacy()
      ..fail = true;
    final files = MemoryFiles(), security = CountingSecurity();
    await VaultStore(files).save(Vault(), security.key);
    final before = prefs.data,
        snapshots = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
    final c = VaultController(
      VaultStore(files),
      security,
      TestReminders(),
      access: AccessSettings(prefs),
    );
    await c.unlock();
    expect(c.unlocked, false);
    expect(prefs.data, before);
    expect(files.slots, snapshots);
    prefs.fail = false;
    await c.unlock();
    expect(c.unlocked, true);
    c.lock();
  });
  test(
    'invalid access settings fail closed before accessing the device key',
    () async {
      for (final data in ['{broken', '{"version":9,"automatic":true}']) {
        final prefs = MemoryPreferences()..data = data;
        final security = CountingSecurity();
        final c = VaultController(
          VaultStore(MemoryFiles()),
          security,
          TestReminders(),
          access: AccessSettings(prefs),
        );
        await c.unlock();
        expect(c.unlocked, false);
        expect(security.unlocks, 0);
      }
    },
  );
  test('sensitive system verification honors cancellation and rejects late results', () async {
    final security = CountingSecurity();
    final c = VaultController(
      VaultStore(MemoryFiles()),
      security,
      TestReminders(),
    );
    await c.unlock();
    security.allowed = false;
    expect(await c.verify(), false);
    expect(security.verifications, 1);
    security.allowed = true;
    expect(await c.verify(), true);
    security.verificationStarted = Completer<void>();
    security.verification = Completer<bool>();
    final pending = c.verify();
    await security.verificationStarted!.future;
    c.lock();
    security.verification!.complete(true);
    expect(await pending, false);
    expect(c.unlocked, false);
  });
  test(
    'locking during legacy cleanup wipes late keys and cannot revive a session',
    () async {
      final prefs = MemoryPreferences()
        ..data = legacy()
        ..writing = Completer<void>()
        ..gate = Completer<void>();
      final security = CountingSecurity();
      final c = VaultController(
        VaultStore(MemoryFiles()),
        security,
        TestReminders(),
        access: AccessSettings(prefs),
      );
      final pending = c.unlock();
      await prefs.writing!.future;
      c.lock();
      prefs.gate!.complete();
      await pending;
      expect(c.unlocked, false);
      expect(security.returnedKey!.every((b) => b == 0), true);
    },
  );

  void size(WidgetTester t) {
    t.view.physicalSize = const Size(482, 984);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Future<void> capture(WidgetTester t, GlobalKey root, String name) async {
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final image =
          await (root.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/review/v8').create(recursive: true);
      await File('build/review/v8/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'automatic Face ID does not loop on cancel and resumes after a true background transition',
    (t) async {
      size(t);
      final security = CountingSecurity()
        ..ios = true
        ..rejectUnlock = true;
      final prefs = MemoryPreferences();
      final c = VaultController(
        VaultStore(MemoryFiles()),
        security,
        TestReminders(),
        access: AccessSettings(prefs),
      );
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      expect(security.unlocks, 1);
      expect(c.unlocked, false);
      expect(find.text('Face ID'), findsOneWidget);
      expect(find.byType(CupertinoTextField), findsNothing);
      await capture(t, root, 'system-lock');
      await t.pump(const Duration(seconds: 1));
      expect(security.unlocks, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(security.unlocks, 1);
      security.rejectUnlock = false;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      expect(security.unlocks, 2);
      c.lock();
      await t.pumpAndSettle();
      expect(security.unlocks, 2);
      await c.unlock();
      await c.setAutomaticUnlock(false);
      c.lock();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(c.unlocked, false);
      expect(security.unlocks, 3);
      final restarted = AccessSettings(prefs);
      await restarted.initialize();
      expect(restarted.automatic, false);
    },
  );
  testWidgets(
    'settings use iPhone passcode and system verification without an App password form',
    (t) async {
      size(t);
      final security = CountingSecurity()..ios = true;
      final prefs = MemoryPreferences();
      final c = VaultController(
        VaultStore(MemoryFiles()),
        security,
        TestReminders(),
        access: AccessSettings(prefs),
      );
      await c.unlock();
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(InfoRoute<void>(builder: (_) => SecurityPage(controller: c)));
      await t.pumpAndSettle();
      expect(find.text('iPhone 密码'), findsOneWidget);
      expect(find.text('Face ID'), findsOneWidget);
      expect(find.text('设置密码'), findsNothing);
      expect(find.text('修改密码'), findsNothing);
      expect(find.byType(CupertinoTextField), findsNothing);
      await capture(t, root, 'system-security-settings');
      await t.tap(find.byKey(const ValueKey('automatic_unlock')));
      await t.pumpAndSettle();
      expect(c.automaticUnlock, false);
      await c.commit(c.vault!.copy(theme: 'dark'));
      await t.pumpAndSettle();
      await capture(t, root, 'system-security-settings-dark');
      c.lock();
      await t.pumpAndSettle();
      expect(find.text('使用密码'), findsNothing);
      await t.tap(find.text('Face ID'));
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      expect(security.unlocks, 2);
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
}
