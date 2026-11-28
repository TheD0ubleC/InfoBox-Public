import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/main.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/contacts/phone_number.dart';
import 'package:infobox/core/contacts/email_presets.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/features/entries/email_logo.dart';
import 'package:infobox/features/cards/card_face.dart';
import 'package:infobox/dev/demo_vault.dart';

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
  void viewport(WidgetTester t) {
    t.view.physicalSize = const Size(482, 984);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/review/v3').create(recursive: true);
      await File('build/review/v3/$name.png')
          .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Finder editorScroll() => find
      .descendant(
        of: find.byKey(const ValueKey('editor_tab_0')),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> preloadBrandBitmaps(WidgetTester t) async {
    final context = t.element(find.byType(EmailLogo).first);
    await t.runAsync(() async {
      for (final preset in emailPresets) {
        final asset = preset.logoAsset;
        if (asset != null && asset.endsWith('.png')) {
          await precacheImage(AssetImage(asset), context);
        }
      }
    });
    await t.pumpAndSettle();
  }

  testWidgets(
    'changing a site while its icon is loading discards the stale response',
    (t) async {
      viewport(t);
      final c = testController();
      await c.unlock();
      final pending = Completer<Uint8List>();
      await t.pumpWidget(InfoBoxApp(controller: c));
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            InfoRoute(
              builder: (_) => EntryEditor(
                controller: c,
                kind: EntryKind.email,
                iconLoader: (_) => pending.future,
              ),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('provider_picker')));
      await t.pumpAndSettle();
      await t.tap(find.text('Gmail'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('field_address')),
        'fictional@example.invalid',
      );
      await t.scrollUntilVisible(
        find.text('获取图标'),
        150,
        scrollable: editorScroll(),
      );
      await t.tap(find.text('获取图标'));
      await t.pump();
      final site = t
          .widget<CupertinoTextField>(
            find.byKey(const ValueKey('field_website')),
          )
          .controller!;
      site.text = 'https://new.example.com';
      pending.complete(
        Uint8List.fromList(img.encodePng(img.Image(width: 8, height: 8))),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(
        c.vault!.active.single.value('website'),
        'https://new.example.com',
      );
      expect(c.vault!.active.single.imageId, isNull);
    },
  );
  Future<void> enter(WidgetTester t, String key, String value) async {
    final f = find.byKey(ValueKey('field_$key'));
    await t.scrollUntilVisible(f, 140, scrollable: editorScroll());
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.enterText(f, value);
    await t.pump();
  }

  testWidgets(
    'visual card editor updates live, toggles CVV, drags fields and persists design through reload',
    (t) async {
      viewport(t);
      final c = testController();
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
          .push(
            InfoRoute(
              builder: (_) => EntryEditor(controller: c, kind: EntryKind.card),
            ),
          );
      await t.pumpAndSettle();
      final number = List.generate(16, (i) => '${i % 10}').join();
      await enter(t, 'name', '旅行卡');
      await enter(t, 'bank', '旅行银行');
      await enter(t, 'number', number);
      expect(
        t
            .widget<CupertinoTextField>(
              find.byKey(const ValueKey('field_number')),
            )
            .obscureText,
        false,
      );
      expect(
        t.widget<CardFace>(find.byType(CardFace)).entry.value('bank'),
        '旅行银行',
      );
      await enter(t, 'cvv', List.filled(3, '0').join());
      expect(
        t
            .widget<CupertinoTextField>(find.byKey(const ValueKey('field_cvv')))
            .obscureText,
        true,
      );
      await t.tap(find.byKey(const ValueKey('toggle_cvv')));
      await t.pump();
      expect(
        t
            .widget<CupertinoTextField>(find.byKey(const ValueKey('field_cvv')))
            .obscureText,
        false,
      );
      await t.tap(find.text('卡面布局'));
      await t.pumpAndSettle();
      final before = t
          .widget<CardFace>(find.byType(CardFace))
          .design!
          .element(CardField.network);
      await t.drag(
        find.byKey(const ValueKey('card_field_network')),
        const Offset(-38, 30),
      );
      await t.pumpAndSettle();
      final after = t
          .widget<CardFace>(find.byType(CardFace))
          .design!
          .element(CardField.network);
      expect(after.x, lessThan(before.x));
      expect(after.y, greaterThan(before.y));
      await t.tap(find.byKey(const ValueKey('show_bank')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('card_field_bank')), findsNothing);
      await capture(t, root, 'card-visual-editor');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      final saved = c.vault!.active.single;
      expect(
        CardDesign.decode(saved.value('cardDesign'))
            .element(CardField.bank)
            .visible,
        false,
      );
      expect(saved.value('bank'), '旅行银行');
      expect(saved.value('number'), number);
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      expect(
        c.vault!.active.single.value('cardDesign'),
        saved.value('cardDesign'),
      );
    },
  );
  testWidgets(
    'region picker stores calling code independently and list copy omits it',
    (t) async {
      viewport(t);
      final c = testController();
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
          .push(
            InfoRoute(
              builder: (_) => EntryEditor(controller: c, kind: EntryKind.phone),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('region_picker')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(CupertinoSearchTextField), '+81');
      await t.pumpAndSettle();
      await capture(t, root, 'country-picker');
      await t.tap(find.text('日本'));
      await t.pumpAndSettle();
      final national = List.filled(11, '0').join();
      await enter(t, 'number', national);
      await enter(t, 'name', '旅行号码');
      await enter(t, 'carrier', '运营商品牌');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      final saved = c.vault!.active.single;
      expect(saved.value('dialCode'), '+81');
      expect(saved.value('countryCode'), 'JP');
      expect(saved.value('nationalNumber'), national);
      expect(PhoneParts.fromEntry(saved).international, saved.value('number'));
      await t.tap(find.byKey(ValueKey('copy_${saved.id}')));
      await t.pumpAndSettle();
      expect((c.security as TestSecurity).clipboard, national);
      await capture(t, root, 'phone-quick-copy');
    },
  );
  testWidgets(
    'all bundled email brands render offline and the chosen preset is saved',
    (t) async {
      viewport(t);
      final c = testController();
      await c.unlock();
      final root = GlobalKey();
      final brands = emailPresets.where((p) => p.logoAsset != null).toList();
      expect(brands.length, 24);
      expect(brands.where((p) => p.logoAsset!.endsWith('.svg')).length, 6);
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: CupertinoApp(
            home: CupertinoPageScaffold(
              child: Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final brand in brands)
                      SizedBox(
                        width: 110,
                        height: 91,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox.square(
                              dimension: 40,
                              child: EmailLogo(brand.logoAsset!),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              brand.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontFamily: 'InfoBox Sans',
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await preloadBrandBitmaps(t);
      await t.pumpAndSettle();
      expect(find.byType(EmailLogo), findsNWidgets(24));
      await capture(t, root, 'email-brand-atlas');
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('邮箱'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add_entry')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('provider_picker')));
      await t.pumpAndSettle();
      expect(find.byType(EmailLogo), findsWidgets);
      await t.tap(find.text('Gmail'));
      await t.pumpAndSettle();
      await enter(t, 'address', 'local@gmail.com');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      final entry = c.vault!.active.single;
      expect(entry.value('presetLogo'), 'gmail.com');
      expect(entry.imageId, isNull);
      expect(c.vault!.assets, isEmpty);
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      expect(find.byType(EmailLogo), findsOneWidget);
      await t.tap(find.text('local@gmail.com'));
      await t.pumpAndSettle();
      expect(find.byType(EmailLogo), findsOneWidget);
      await capture(t, root, 'default-email-brand');
    },
  );
  testWidgets(
    'email presets offer aliases, website icons fetch only on tap and persist encrypted',
    (t) async {
      viewport(t);
      final c = testController();
      await c.unlock();
      final root = GlobalKey();
      var fetches = 0;
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 32, height: 32)),
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            InfoRoute(
              builder: (_) => EntryEditor(
                controller: c,
                kind: EntryKind.email,
                iconLoader: (url) async {
                  fetches++;
                  expect(url, 'https://proton.me');
                  return png;
                },
              ),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('provider_picker')));
      await t.pumpAndSettle();
      await preloadBrandBitmaps(t);
      await capture(t, root, 'email-presets');
      await t.enterText(find.byType(CupertinoSearchTextField), 'proton');
      await t.pumpAndSettle();
      await t.tap(find.text('Proton Mail'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<CupertinoTextField>(
              find.byKey(const ValueKey('field_address')),
            )
            .controller!
            .selection
            .baseOffset,
        0,
      );
      await enter(t, 'address', 'local@old.invalid');
      await t.ensureVisible(find.text('@pm.me'));
      await t.pumpAndSettle();
      await t.tap(find.text('@pm.me'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<CupertinoTextField>(
              find.byKey(const ValueKey('field_address')),
            )
            .controller!
            .text,
        'local@pm.me',
      );
      expect(fetches, 0);
      expect(
        t
            .widget<CupertinoTextField>(
              find.byKey(const ValueKey('field_address')),
            )
            .controller!
            .selection
            .baseOffset,
        5,
      );
      await t.scrollUntilVisible(
        find.text('获取图标'),
        180,
        scrollable: editorScroll(),
      );
      expect(find.byType(EmailLogo), findsOneWidget);
      await t.tap(find.text('获取图标'));
      await t.pumpAndSettle();
      expect(fetches, 1);
      expect(find.byType(EmailLogo), findsNothing);
      await capture(t, root, 'website-icon');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      final saved = c.vault!.active.single;
      expect(saved.value('provider'), 'Proton Mail');
      expect(saved.value('website'), 'https://proton.me');
      expect(c.vault!.assets[saved.imageId], png);
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      expect(c.vault!.assets[saved.imageId], png);
    },
  );
  testWidgets(
    'nine generated sample entries render in both themes and remain independent of user vault',
    (t) async {
      viewport(t);
      final c = testController();
      await c.unlock();
      final v = buildDemoVault();
      v.validate();
      expect(v.active.length, 9);
      for (final kind in EntryKind.values) {
        expect(v.active.where((e) => e.kind == kind).length, 3);
      }
      await c.commit(v);
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      await capture(t, root, 'examples-light');
      await c.commit(c.vault!.copy(theme: 'dark'));
      await t.pumpAndSettle();
      await capture(t, root, 'examples-dark');
    },
  );
}
