import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/main.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/contacts/phone_number.dart';
import 'package:infobox/core/device_preview/iphone_preview.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('InfoBox Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC.ttf'));
    final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')
      ..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      );
    await Future.wait([font.load(), icons.load()]);
  });
  for (final kind in [EntryKind.card, EntryKind.phone]) {
    testWidgets(
      '${kind.name} form creates, edits and deletes with the expected field visibility',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final c = testController();
        await c.unlock();
        await tester.pumpWidget(InfoBoxApp(controller: c));
        await tester.pumpAndSettle();
        await tester.tap(find.text(kind == EntryKind.card ? '银行卡' : '手机号'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('add_entry')));
        await tester.pumpAndSettle();
        Future<void> field(String key, String value) async {
          final f = find.byKey(ValueKey('field_$key'));
          if (f.evaluate().isEmpty) {
            await tester.scrollUntilVisible(f, 250);
          } else {
            await tester.ensureVisible(f);
          }
          await tester.pumpAndSettle();
          await tester.enterText(f, value);
        }

        final number = List.generate(16, (i) => (i % 10).toString()).join();
        final cvv = List.filled(3, '0').join();
        if (kind == EntryKind.card) {
          await field('name', 'Fictional Card');
          await field('bank', 'Fictional Bank');
          await field('number', number);
          await field('cvv', cvv);
        } else {
          await tester.tap(find.byKey(const ValueKey('region_picker')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('日本'));
          await tester.pumpAndSettle();
          await field('number', '000000000');
          await field('carrier', 'Fictional MVNO');
          await field('underlyingNetwork', 'Fictional Network');
          await field('cycle', '90');
          await field('deadline', dateText(addCalendarDays(DateTime.now(), 6)));
        }
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(c.vault!.active.single.kind, kind);
        final title = kind == EntryKind.phone
            ? displayPhoneTitle(c.vault!.active.single)
            : c.vault!.active.single.title;
        await tester.tap(
          kind == EntryKind.card
              ? find.byKey(ValueKey('card_entry_${c.vault!.active.single.id}'))
              : find.text(title).first,
        );
        await tester.pumpAndSettle();
        if (kind == EntryKind.card) {
          expect(find.text(number), findsNothing);
          expect(find.text(cvv), findsNothing);
          // A rejected secondary authentication cannot prevent viewing during
          // the already authorized vault session.
          (c.security as TestSecurity).allowed = false;
          final revealNumber = find.byKey(const ValueKey('reveal_number'));
          final revealCvv = find.byKey(const ValueKey('reveal_cvv'));
          await tester.ensureVisible(revealNumber);
          await tester.tap(revealNumber);
          await tester.pumpAndSettle();
          expect(find.text(number), findsOneWidget);
          await tester.ensureVisible(revealCvv);
          await tester.tap(revealCvv);
          await tester.pumpAndSettle();
          expect(find.text(cvv), findsOneWidget);
          await tester.pump(const Duration(seconds: 21));
          expect(find.text(number), findsNothing);
          expect(find.text(cvv), findsNothing);
          await tester.tap(revealCvv);
          await tester.pumpAndSettle();
          expect(find.text(cvv), findsOneWidget);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
          expect(c.unlocked, true);
          expect(find.text(cvv), findsNothing);
          (c.security as TestSecurity).allowed = true;
        } else {
          expect(c.vault!.active.single.value('carrier'), 'Fictional MVNO');
          expect(
            c.vault!.active.single.value('underlyingNetwork'),
            'Fictional Network',
          );
        }
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await field('name', 'Edited Fictional');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(c.vault!.active.single.title, 'Edited Fictional');
        await tester.scrollUntilVisible(find.text('删除资料').hitTestable(), 180);
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除资料'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        expect(c.vault!.active, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'preview retains 430 x 932 metrics, insets and pointer coordinates when scaled',
    (tester) async {
      tester.view.physicalSize = const Size(800, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      MediaQueryData? seen;
      var tapped = false;
      await tester.pumpWidget(
        CupertinoApp(
          home: IPhonePreview(
            child: Builder(
              builder: (c) {
                seen = MediaQuery.of(c);
                return Center(
                  child: CupertinoButton(
                    onPressed: () => tapped = true,
                    child: const Text('tap'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(seen!.size, const Size(430, 932));
      expect(seen!.padding, const EdgeInsets.only(top: 59, bottom: 34));
      await tester.tap(find.text('tap'));
      expect(tapped, true);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'unlock, add email via form, search, detail, edit, delete and relock',
    (tester) async {
      tester.view.physicalSize = const Size(700, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = testController();
      await tester.pumpWidget(InfoBoxApp(controller: c));
      await tester.tap(find.text('解锁'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add_entry')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('邮箱').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('field_address')),
        'fictional@example.invalid',
      );
      await tester.tap(find.byKey(const ValueKey('provider_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gmail'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('field_address')),
        'fictional@example.invalid',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(c.vault!.active.length, 1);
      await tester.tap(find.text('fictional@example.invalid').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('field_name')), '测试邮箱');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(c.vault!.active.single.title, '测试邮箱');
      await tester.ensureVisible(find.text('删除资料'));
      await tester.tap(find.text('删除资料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(c.vault!.active, isEmpty);
      expect(c.vault!.entries.single.deleted, true);
      c.lock();
      await tester.pumpAndSettle();
      expect(find.text('解锁'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'light and dark populated vaults render without overflow; capture preview',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = testController();
      await c.unlock();
      await c.saveEntry(
        VaultEntry.create(EntryKind.card, {
          'name': '旅行备用卡',
          'bank': '发卡机构',
          'network': 'Visa',
        }),
      );
      await c.saveEntry(
        VaultEntry.create(EntryKind.email, {
          'name': '个人邮箱',
          'address': 'fictional@example.invalid',
          'provider': 'Example',
        }),
      );
      await c.saveEntry(
        VaultEntry.create(EntryKind.phone, {
          'name': '旅行号码',
          'carrier': '虚构运营商',
          'deadline': dateText(addCalendarDays(DateTime.now(), 6)),
        }),
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: InfoBoxApp(controller: c),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/review').create(recursive: true);
        await File('build/review/light.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await c.commit(c.vault!.copy(theme: 'dark'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('build/review/dark.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    },
  );
}
