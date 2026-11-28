import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/app/controller.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/security/access_settings.dart';
import 'package:infobox/core/security/platform_security.dart';
import 'package:infobox/core/storage/vault_store.dart';
import 'package:infobox/core/storage/session_draft.dart';
import 'package:infobox/core/security/crypto.dart';
import 'package:infobox/features/entries/detail.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/features/entries/fields.dart';
import 'package:infobox/features/security/security_page.dart';
import 'package:infobox/features/settings/settings.dart';
import 'package:infobox/main.dart';

import 'support.dart';

class ResumeSecurity extends TestSecurity {
  int unlocks = 0;
  bool cancelled = false;
  @override
  bool get isSimulation => false;
  @override
  Future<DeviceAuthInfo> authenticationInfo() async =>
      const DeviceAuthInfo(label: 'Face ID', available: true, biometric: true);
  @override
  Future<Uint8List> unlockKey() async {
    unlocks++;
    if (cancelled) throw StateError('cancelled test authentication');
    return super.unlockKey();
  }
}

class ResumePreferences implements AccessPreferences {
  String? value;
  bool fail = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async {
    if (fail) throw StateError('injected write failure');
    this.value = value;
  }
}

class PausingReminders extends TestReminders {
  Completer<String>? pending;
  @override
  Future<String> schedule(Vault vault) =>
      pending?.future ?? super.schedule(vault);
}

class MemoryDraftFile implements SessionDraftFile {
  Uint8List? bytes;
  @override
  Future<Uint8List?> read(int maxBytes) async => bytes;
  @override
  Future<void> write(Uint8List bytes) async => this.bytes = bytes;
  @override
  Future<void> remove() async => bytes = null;
}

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
  test('background recovery stays unavailable until authentication, never writes drafts and is discarded by manual lock', () async {
    final files = MemoryFiles(), security = ResumeSecurity();
    final c = VaultController(VaultStore(files), security, TestReminders());
    await c.unlock();
    await c.commit(c.vault!);
    final before = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
    final state = {
      'version': 1,
      'home': {'query': 'private unsaved search'},
      'pages': [],
    };
    c.lockForBackground(state);
    expect(c.unlocked, false);
    expect(c.takeResumedState(), isNull);
    security.cancelled = true;
    await c.unlock();
    expect(c.unlocked, false);
    // Another background event must not discard recovery after a cancelled prompt.
    c.lockForBackground({});
    security.cancelled = false;
    await c.unlock();
    expect(c.takeResumedState(), state);
    expect(c.takeResumedState(), isNull);
    expect(files.slots, before);
    c.lockForBackground(state);
    c.lock();
    await c.unlock();
    expect(c.takeResumedState(), isNull);
    expect(files.slots, before);
    c.lockForBackground(state);
    await c.unlock();
    // A second switch may happen before the first restored frame is rendered.
    c.lockForBackground({});
    await c.unlock();
    expect(c.takeResumedState(), state);
    c.lockForBackground({'invalid': Object()});
    expect(c.unlocked, false);
  });
  test('all lock policies persist, legacy defaults immediately and failed writes preserve the chosen policy', () async {
    final prefs = ResumePreferences()..value = '{"version":2,"automatic":true}';
    final access = AccessSettings(prefs);
    await access.initialize();
    expect(access.lockAfterSeconds, 0);
    for (final seconds in AccessSettings.lockDelays.keys) {
      await access.setLockDelay(seconds);
      final restored = AccessSettings(prefs);
      await restored.initialize();
      expect(restored.lockAfterSeconds, seconds);
    }
    prefs.fail = true;
    await expectLater(access.setLockDelay(60), throwsStateError);
    expect(access.lockAfterSeconds, -1);
    await expectLater(access.setLockDelay(99), throwsArgumentError);
    expect(jsonDecode(prefs.value!).containsKey('password'), false);
  });
  test('disk editor checkpoint is authenticated, expires and clears pending writes', () async {
    final dir = await Directory.systemTemp.createTemp('infobox-draft-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/editor.enc');
    final disk = DiskSessionDraftFile(file);
    var now = DateTime.utc(2026, 11, 26);
    final drafts = SessionDraftStore(disk, now: () => now);
    final key = randomBytes(32);
    final state = {
      'version': 1,
      'home': <String, dynamic>{},
      'pages': [
        {
          'state': {'name': 'fictional editor checkpoint'},
        },
      ],
    };
    await drafts.save(state, key);
    final bytes = await file.readAsBytes();
    expect(
      latin1.decode(bytes),
      isNot(contains('fictional editor checkpoint')),
    );
    final restarted = SessionDraftStore(disk, now: () => now);
    expect(await restarted.read(randomBytes(32)), isNull);
    expect(await restarted.read(key), state);
    bytes[bytes.length - 1] ^= 1;
    await file.writeAsBytes(bytes);
    expect(await restarted.read(key), isNull);
    await restarted.save(state, key);
    now = now.add(const Duration(days: 1));
    expect(await restarted.read(key), isNull);
    expect(await file.exists(), false);
    final pending = restarted.save(state, key);
    await restarted.clear();
    await pending;
    expect(await file.exists(), false);
  });

  void size(WidgetTester t) {
    t.view.physicalSize = const Size(482, 984);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  void background(WidgetTester t) {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void resume(WidgetTester t) {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/review/v9').create(recursive: true);
      await File('build/review/v9/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('a host launch route cannot cover an unlocked card editor', (
    t,
  ) async {
    size(t);
    final c = VaultController(
      VaultStore(MemoryFiles()),
      ResumeSecurity(),
      TestReminders(),
      access: AccessSettings(ResumePreferences()),
    );
    await c.unlock();
    await c.setLockDelay(-1);
    await t.pumpWidget(InfoBoxApp(controller: c, preview: false));
    await t.pumpAndSettle();
    await t.tap(find.text('银行卡'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add_entry')));
    await t.pumpAndSettle();
    final editor = t.state(find.byType(EntryEditor));
    background(t);
    resume(t);
    for (final call in const [
      MethodCall('pushRoute', '/'),
      MethodCall('pushRouteInformation', {'location': '/'}),
    ]) {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        const JSONMethodCodec().encodeMethodCall(call),
        (_) {},
      );
    }
    await t.pumpAndSettle();
    expect(find.byType(EntryEditor), findsOneWidget);
    expect(t.state(find.byType(EntryEditor)), same(editor));
  });

  testWidgets(
    'card editor checkpoint survives a new application and controller in never-lock mode',
    (t) async {
      size(t);
      final files = MemoryFiles(), draftFile = MemoryDraftFile();
      final security = ResumeSecurity(), preferences = ResumePreferences();
      VaultController newController() => VaultController(
        VaultStore(files),
        security,
        TestReminders(),
        access: AccessSettings(preferences),
        drafts: SessionDraftStore(draftFile),
      );
      final original = newController();
      await original.unlock();
      await original.setLockDelay(-1);
      await t.pumpWidget(InfoBoxApp(controller: original, preview: false));
      await t.pumpAndSettle();
      await t.tap(find.text('银行卡'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add_entry')));
      await t.pumpAndSettle();
      final fields = {
        'name': '重启后的测试草稿',
        'bank': '虚构机构',
        'number': List.filled(16, '0').join(),
        'cvv': List.generate(3, (i) => '$i').join(),
      };
      Finder field(String name) => find.byKey(ValueKey('field_$name'));
      for (final item in fields.entries) {
        final input = field(item.key);
        await t.ensureVisible(input);
        await t.pumpAndSettle();
        await t.enterText(input, item.value);
      }
      background(t);
      await t.idle();
      expect(original.unlocked, true);
      expect(draftFile.bytes, isNotNull);
      expect(files.slots, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      resume(t);
      final restarted = newController();
      security.cancelled = true;
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: InfoBoxApp(controller: restarted, preview: false),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(EntryEditor), findsNothing);
      expect(restarted.vault, isNull);
      security.cancelled = false;
      await t.tap(find.text('Face ID'));
      await t.pumpAndSettle();
      expect(restarted.lockAfterSeconds, -1);
      expect(find.byType(EntryEditor), findsOneWidget);
      for (final item in fields.entries) {
        expect(
          t.widget<CupertinoTextField>(field(item.key)).controller!.text,
          item.value,
        );
      }
      expect(t.widget<CupertinoTextField>(field('cvv')).obscureText, true);
      await capture(t, boundary, 'restarted-card-draft');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(restarted.vault!.active.single.title, fields['name']);
      expect(draftFile.bytes, isNull);
      await t.pumpWidget(const SizedBox.shrink());
      restarted.lock();
      original.lock();
    },
  );

  for (final delay in [0, -1]) {
    testWidgets(
      'repeated app switches without background frames preserve the editor ($delay)',
      (t) async {
        size(t);
        final c = VaultController(
          VaultStore(MemoryFiles()),
          ResumeSecurity(),
          TestReminders(),
          access: AccessSettings(ResumePreferences()),
        );
        await c.unlock();
        await c.setLockDelay(delay);
        await t.pumpWidget(InfoBoxApp(controller: c, preview: false));
        await t.pumpAndSettle();
        await t.tap(find.text('银行卡'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('add_entry')));
        await t.pumpAndSettle();
        final name = find.byKey(const ValueKey('field_name'));
        await t.ensureVisible(name);
        await t.pumpAndSettle();
        await t.enterText(name, '反复切换的草稿');
        await t.pumpAndSettle();
        final number = List.filled(16, '0').join();
        final fields = {
          'bank': '虚构机构',
          'number': number,
          'holder': 'ALEX EXAMPLE',
          'expiry': '12/30',
          'cvv': List.generate(3, (i) => '$i').join(),
        };
        for (final e in fields.entries) {
          final field = find.byKey(ValueKey('field_${e.key}'));
          await t.ensureVisible(field);
          await t.pumpAndSettle();
          await t.enterText(field, e.value);
        }
        await t.pumpAndSettle();
        for (var i = 0; i < 4; i++) {
          background(t);
          // iOS can suspend rendering before a locked frame is built.
          resume(t);
          await t.pumpAndSettle();
          expect(find.byType(EntryEditor), findsOneWidget, reason: 'switch $i');
          for (final e in {...fields, 'name': '反复切换的草稿'}.entries) {
            final field = find.byKey(ValueKey('field_${e.key}'));
            await t.ensureVisible(field);
            await t.pumpAndSettle();
            expect(
              t.widget<CupertinoTextField>(field).controller!.text,
              e.value,
            );
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        c.lock();
      },
    );
  }
  for (final resumeBeforeCompletion in [false, true]) {
    testWidgets(
      'switching again while unlock finishes retains the pending page ($resumeBeforeCompletion)',
      (t) async {
        size(t);
        final reminders = PausingReminders();
        final c = VaultController(
          VaultStore(MemoryFiles()),
          ResumeSecurity(),
          reminders,
        );
        await c.unlock();
        await t.pumpWidget(InfoBoxApp(controller: c, preview: false));
        await t.pumpAndSettle();
        await t.tap(find.text('邮箱'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('add_entry')));
        await t.pumpAndSettle();
        final name = find.byKey(const ValueKey('field_name'));
        await t.ensureVisible(name);
        await t.pumpAndSettle();
        await t.enterText(name, '认证交接期间的草稿');
        await t.pumpAndSettle();
        background(t);
        await t.pumpAndSettle();
        final pending = reminders.pending = Completer<String>();
        resume(t);
        // Flush authentication futures without allowing a new navigation frame.
        await t.idle();
        expect(c.busy, true);
        background(t);
        if (resumeBeforeCompletion) resume(t);
        pending.complete('未启用');
        reminders.pending = null;
        await t.pumpAndSettle();
        if (!resumeBeforeCompletion) resume(t);
        await t.pumpAndSettle();
        expect(find.byType(EntryEditor), findsOneWidget);
        expect(
          t.widget<CupertinoTextField>(name).controller!.text,
          '认证交接期间的草稿',
        );
        await t.pumpWidget(const SizedBox.shrink());
        c.lock();
      },
    );
  }

  for (final kind in EntryKind.values) {
    testWidgets(
      '${kind.name} unsaved editor and underlying category survive immediate lock and reauthentication',
      (t) async {
        size(t);
        final security = ResumeSecurity();
        final c = VaultController(
          VaultStore(MemoryFiles()),
          security,
          TestReminders(),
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
        await t.tap(find.text(kindLabel(kind)));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('add_entry')));
        await t.pumpAndSettle();
        final name = find.byKey(const ValueKey('field_name'));
        await t.ensureVisible(name);
        await t.pumpAndSettle();
        await t.enterText(name, '未保存的测试草稿');
        await t.pumpAndSettle();
        background(t);
        await t.pumpAndSettle();
        expect(c.unlocked, false);
        expect(find.byType(EntryEditor), findsNothing);
        resume(t);
        await t.pumpAndSettle();
        expect(find.byType(EntryEditor), findsOneWidget);
        expect(t.widget<CupertinoTextField>(name).controller!.text, '未保存的测试草稿');
        expect(c.vault!.active, isEmpty);
        expect(security.unlocks, 2);
        await capture(t, root, 'restored-${kind.name}-draft');
        t.state<NavigatorState>(find.byType(Navigator).first).pop();
        await t.pumpAndSettle();
        expect(find.text('暂无${kindLabel(kind)}'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
        c.lock();
      },
    );
  }
  testWidgets(
    'returning to a card detail preserves its route and scroll while sensitive fields hide again',
    (t) async {
      size(t);
      final c = VaultController(
        VaultStore(MemoryFiles()),
        ResumeSecurity(),
        TestReminders(),
      );
      await c.unlock();
      final number = List.filled(16, '0').join();
      final entry = VaultEntry.create(EntryKind.card, {
        'name': '卡片详情恢复',
        'bank': '测试机构',
        'number': number,
        'holder': 'ALEX EXAMPLE',
        'notes': List.filled(25, '详情滚动恢复').join('\n'),
        'cvv': List.generate(3, (i) => '$i').join(),
      });
      await c.saveEntry(entry);
      await t.pumpWidget(InfoBoxApp(controller: c));
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('card_entry_${entry.id}')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byIcon(CupertinoIcons.eye).first);
      await t.pumpAndSettle();
      await t.tap(find.byIcon(CupertinoIcons.eye).first);
      await t.pumpAndSettle();
      expect(find.text(number), findsOneWidget);
      await t.drag(find.byType(ListView), const Offset(0, -120));
      await t.pumpAndSettle();
      final scrolling = find.descendant(
        of: find.byType(EntryDetail),
        matching: find.byType(Scrollable),
      );
      final offset = t.state<ScrollableState>(scrolling).position.pixels;
      expect(offset, greaterThan(0));
      background(t);
      await t.pumpAndSettle();
      resume(t);
      await t.pumpAndSettle();
      expect(find.byType(EntryDetail), findsOneWidget);
      expect(find.text(number), findsNothing);
      expect(
        t.state<ScrollableState>(scrolling).position.pixels,
        closeTo(offset, 1),
      );
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
  testWidgets(
    'grace period keeps a page until expiry and checks the deadline even when background timers did not run',
    (t) async {
      size(t);
      var now = DateTime.utc(2026, 11, 8);
      final security = ResumeSecurity();
      final c = VaultController(
        VaultStore(MemoryFiles()),
        security,
        TestReminders(),
        access: AccessSettings(ResumePreferences()),
      );
      await c.unlock();
      await c.setLockDelay(30);
      await t.pumpWidget(InfoBoxApp(controller: c, now: () => now));
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            InfoRoute<void>(
              location: const SessionLocation('settings'),
              builder: (_) => SettingsPage(controller: c),
            ),
          );
      await t.pumpAndSettle();
      final page = t.state(find.byType(SettingsPage));
      background(t);
      await t.pumpAndSettle();
      now = now.add(const Duration(seconds: 29));
      resume(t);
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      expect(security.unlocks, 1);
      expect(identical(page, t.state(find.byType(SettingsPage))), true);
      background(t);
      await t.pumpAndSettle();
      now = now.add(const Duration(seconds: 31));
      resume(t);
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      expect(security.unlocks, 2);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(identical(page, t.state(find.byType(SettingsPage))), false);
      background(t);
      now = now.add(const Duration(seconds: 31));
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(c.unlocked, false);
      resume(t);
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      expect(security.unlocks, 3);
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
  testWidgets(
    'never-lock choice preserves live navigation and drafts but still covers the task-switcher preview',
    (t) async {
      size(t);
      var now = DateTime.utc(2026, 11, 8);
      final security = ResumeSecurity();
      final c = VaultController(
        VaultStore(MemoryFiles()),
        security,
        TestReminders(),
        access: AccessSettings(ResumePreferences()),
      );
      await c.unlock();
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c, now: () => now),
        ),
      );
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(
        InfoRoute<void>(
          location: const SessionLocation('security'),
          builder: (_) => SecurityPage(controller: c),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('lock_delay_picker')));
      await t.pumpAndSettle();
      await capture(t, root, 'lock-policy-options');
      await t.tap(
        find.descendant(
          of: find.byType(CupertinoActionSheetAction),
          matching: find.text('不锁定'),
        ),
      );
      await t.pumpAndSettle();
      expect(c.lockAfterSeconds, -1);
      nav.pop();
      await t.pumpAndSettle();
      await t.tap(find.text('邮箱'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add_entry')));
      await t.pumpAndSettle();
      final name = find.byKey(const ValueKey('field_name'));
      await t.ensureVisible(name);
      await t.pumpAndSettle();
      await t.enterText(name, '保留的草稿');
      await t.pumpAndSettle();
      final page = t.state(find.byType(EntryEditor));
      background(t);
      await t.pumpAndSettle();
      expect(c.unlocked, true);
      await capture(t, root, 'never-lock-background-shield');
      now = now.add(const Duration(days: 1));
      resume(t);
      await t.pumpAndSettle();
      expect(security.unlocks, 1);
      expect(identical(page, t.state(find.byType(EntryEditor))), true);
      expect(t.widget<CupertinoTextField>(name).controller!.text, '保留的草稿');
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
  testWidgets(
    'pending private logo bytes survive encrypted draft recovery without being persisted early',
    (t) async {
      size(t);
      final files = MemoryFiles(), security = ResumeSecurity();
      final c = VaultController(VaultStore(files), security, TestReminders());
      await c.unlock();
      final entry = VaultEntry.create(EntryKind.email, {
        'address': 'draft@example.invalid',
        'provider': '测试服务商',
        'website': 'https://example.invalid',
      });
      await c.saveEntry(entry);
      final before = files.slots.map((k, v) => MapEntry(k, List<int>.from(v)));
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 32, height: 32)),
      );
      await t.pumpWidget(InfoBoxApp(controller: c));
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            InfoRoute<void>(
              location: SessionLocation('editor', {
                'kind': 'email',
                'id': entry.id,
              }),
              builder: (_) => EntryEditor(
                controller: c,
                kind: EntryKind.email,
                entry: entry,
                iconLoader: (_) async => png,
              ),
            ),
          );
      await t.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('editor_tab_0')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(find.text('获取图标'), 160, scrollable: scroll);
      await t.pumpAndSettle();
      await t.tap(find.text('获取图标'));
      await t.pumpAndSettle();
      expect(c.vault!.assets, isEmpty);
      background(t);
      await t.pumpAndSettle();
      resume(t);
      await t.pumpAndSettle();
      expect(files.slots, before);
      expect(c.vault!.assets, isEmpty);
      final images = t
          .widgetList<Image>(find.byType(Image))
          .where((i) => i.image is MemoryImage);
      expect(images, isNotEmpty);
      expect((images.first.image as MemoryImage).bytes, png);
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(c.vault!.assets.values.single, png);
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
  testWidgets(
    'pending import conflict selections survive background lock without applying the import',
    (t) async {
      size(t);
      final c = VaultController(
        VaultStore(MemoryFiles()),
        ResumeSecurity(),
        TestReminders(),
      );
      await c.unlock();
      final original = VaultEntry.create(EntryKind.email, {
        'address': 'conflict@example.invalid',
        'name': '初始版本',
      });
      await c.saveEntry(
        original.edit(fields: {...original.fields, 'name': '本机版本'}),
      );
      final incoming = Vault(
        entries: [
          original.edit(fields: {...original.fields, 'name': '导入版本'}),
        ],
      );
      await t.pumpWidget(InfoBoxApp(controller: c));
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(
        InfoRoute<void>(
          location: const SessionLocation('settings'),
          builder: (_) => SettingsPage(controller: c),
        ),
      );
      await t.pumpAndSettle();
      nav.push(
        InfoRoute<void>(
          location: const SessionLocation('import'),
          builder: (_) => ImportPreview(controller: c, incoming: incoming),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('使用导入'));
      await t.pumpAndSettle();
      background(t);
      await t.pumpAndSettle();
      resume(t);
      await t.pumpAndSettle();
      expect(find.byType(ImportPreview), findsOneWidget);
      expect(c.vault!.active.single.value('name'), '本机版本');
      await t.tap(find.text('导入'));
      await t.pumpAndSettle();
      expect(c.vault!.active.single.value('name'), '导入版本');
      expect(find.byType(SettingsPage), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      c.lock();
    },
  );
}
