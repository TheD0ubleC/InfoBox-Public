import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/main.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/contacts/phone_number.dart';
import 'package:infobox/core/contacts/regions.dart';
import 'package:infobox/features/cards/card_face.dart';
import 'package:infobox/features/entries/country_flag.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/features/entries/detail.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loaders = [
      for (final (name, path) in [
        ('InfoBox Sans', 'assets/fonts/NotoSansSC.ttf'),
        ('InfoBox Serif', 'assets/fonts/NotoSerifSC.ttf'),
        ('InfoBox Mono', 'assets/fonts/JetBrainsMono.ttf'),
        (
          'packages/cupertino_icons/CupertinoIcons',
          'packages/cupertino_icons/assets/CupertinoIcons.ttf',
        ),
      ])
        FontLoader(name)..addFont(rootBundle.load(path)),
    ];
    await Future.wait(loaders.map((l) => l.load()));
  });
  test('all phone regions have bundled vector flags without scripts or raster substitutes', () async {
    for (final region in phoneRegions) {
      final text = await rootBundle.loadString(
        'assets/flags/${region.iso.toLowerCase()}.svg',
      );
      expect(text, contains('<svg'), reason: region.iso);
      expect(
        RegExp(
          r'<(?:\w+:)?(?:image|script)\b',
          caseSensitive: false,
        ).hasMatch(text),
        false,
        reason: region.iso,
      );
      if (region.iso == 'US') {
        expect(text, isNot(contains('<marker')));
        expect(RegExp('<use ').allMatches(text).length, 50);
      }
    }
  });
  test('phone display inserts one space without changing canonical or copied digits', () {
    final e = VaultEntry.create(EntryKind.phone, {
      'countryCode': 'JP',
      'number': '+819000000000',
      'nationalNumber': '09000000000',
    });
    expect(displayPhoneNumber(e), '+81 9000000000');
    expect(
      displayPhoneNumber(e.edit(fields: {...e.fields, 'countryCode': 'jp'})),
      '+81 9000000000',
    );
    expect(displayPhoneTitle(e), '+81 9000000000');
    expect(e.value('number'), '+819000000000');
    expect(PhoneParts.fromEntry(e).national, '09000000000');
    final ambiguous = VaultEntry.create(EntryKind.phone, {
      'number': '+12025550123',
    });
    expect(PhoneParts.knownRegion(ambiguous), isNull);
    expect(displayPhoneNumber(ambiguous), '+1 2025550123');
    final unknown = VaultEntry.create(EntryKind.phone, {'number': '12345'});
    expect(PhoneParts.knownRegion(unknown), isNull);
    expect(displayPhoneNumber(unknown), '12345');
  });
  test('font settings are backward compatible, round trip and reject unsupported values', () {
    final legacy =
        jsonDecode(const CardDesign().encode()) as Map<String, dynamic>;
    legacy.remove('font');
    for (final item in legacy['elements']) {
      (item as Map).remove('font');
      item.remove('weight');
    }
    final old = CardDesign.decode(jsonEncode(legacy));
    expect(old.font, CardTypeface.sans);
    expect(old.element(CardField.network).resolvedWeight, 600);
    final d = old
        .copy(font: CardTypeface.serif)
        .update(
          old
              .element(CardField.number)
              .copy(font: CardTypeface.mono, weight: 700),
        );
    final loaded = CardDesign.decode(d.encode());
    expect(loaded.font, CardTypeface.serif);
    expect(loaded.element(CardField.number).font, CardTypeface.mono);
    expect(loaded.element(CardField.number).resolvedWeight, 700);
    expect(
      loaded
          .update(loaded.element(CardField.number).copy(inheritFont: true))
          .element(CardField.number)
          .font,
      isNull,
    );
    final invalid = jsonDecode(d.encode()) as Map;
    invalid['font'] = 'unbundled';
    expect(() => CardDesign.decode(jsonEncode(invalid)), throwsFormatException);
  });
  void size(WidgetTester t) {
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
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/review/v4').create(recursive: true);
      await File('build/review/v4/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'SVG flags precede phone titles, numbers are spaced, card headings precede faces',
    (t) async {
      size(t);
      final c = testController();
      await c.unlock();
      final card = VaultEntry.create(EntryKind.card, {
        'name': '旅行银行卡',
        'bank': '旅行银行',
        'network': 'Visa',
      });
      await c.saveEntry(card);
      for (final (name, iso, dial) in [
        ('日本 eSIM', 'JP', '+81'),
        ('英国保号卡', 'GB', '+44'),
        ('备用号码', 'CN', '+86'),
      ]) {
        await c.saveEntry(
          VaultEntry.create(EntryKind.phone, {
            'name': name,
            'countryCode': iso,
            'nationalNumber': '00000000000',
            'number': '${dial}00000000000',
          }),
        );
      }
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t.getBottomLeft(find.text('旅行银行').first).dy,
        lessThan(t.getTopLeft(find.byType(CardFace).first).dy),
      );
      expect(find.text('旅行银行卡'), findsNothing);
      expect(
        t.getTopLeft(find.byType(CardFace).first).dy,
        lessThan(t.getTopLeft(find.text('日本 eSIM')).dy),
      );
      await capture(t, root, 'cards-first-heading');
      await t.tap(find.text('手机号'));
      await t.pumpAndSettle();
      expect(find.byType(CountryFlag), findsNWidgets(3));
      expect(find.byType(SvgPicture), findsNWidgets(3));
      final jp = find.byWidgetPredicate(
        (w) => w is CountryFlag && w.region.iso == 'JP',
      );
      expect(
        t.getTopLeft(jp).dx,
        lessThan(t.getTopLeft(find.text('日本 eSIM')).dx),
      );
      expect(find.text('+81 0000000000'), findsOneWidget);
      await capture(t, root, 'phone-flags-light');
      await c.commit(c.vault!.copy(theme: 'dark'));
      await t.pumpAndSettle();
      await capture(t, root, 'phone-flags-dark');
      await t.tap(find.text('日本 eSIM'));
      await t.pumpAndSettle();
      expect(find.text('+81 0000000000'), findsOneWidget);
      expect(find.byType(CountryFlag), findsOneWidget);
      await capture(t, root, 'phone-detail');
    },
  );
  testWidgets(
    'card font picker updates preview, allows field override and persists after reopen',
    (t) async {
      size(t);
      final c = testController();
      await c.unlock();
      final e = VaultEntry.create(EntryKind.card, {
        'name': '旅行银行卡',
        'bank': '旅行银行',
        'number': List.generate(16, (i) => '${i % 10}').join(),
        'holder': 'ALEX EXAMPLE',
        'network': 'Visa',
        'expiry': '12/30',
      });
      await c.saveEntry(e);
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
              builder: (_) =>
                  EntryEditor(controller: c, kind: EntryKind.card, entry: e),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.text('卡面布局'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('card_font_picker')));
      await t.pumpAndSettle();
      await capture(t, root, 'font-picker');
      await t.tap(find.text('宋体 1234'));
      await t.pumpAndSettle();
      expect(
        t.widget<CardFace>(find.byType(CardFace)).design!.font,
        CardTypeface.serif,
      );
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('editor_tab_1')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('field_font_picker')),
        140,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('field_font_picker')));
      await t.pumpAndSettle();
      await t.tap(find.text('等宽 1234'));
      await t.pumpAndSettle();
      await t.tap(find.text('粗体'));
      await t.pumpAndSettle();
      final preview = t.widget<CardFace>(find.byType(CardFace)).design!;
      expect(preview.element(CardField.number).font, CardTypeface.mono);
      expect(preview.element(CardField.number).resolvedWeight, 700);
      await capture(t, root, 'font-layout-preview');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      final restored = CardDesign.decode(
        c.vault!.active.single.value('cardDesign'),
      );
      expect(restored.font, CardTypeface.serif);
      expect(restored.element(CardField.number).font, CardTypeface.mono);
      expect(restored.element(CardField.number).resolvedWeight, 700);
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            InfoRoute(
              builder: (_) => EntryDetail(controller: c, id: e.id),
            ),
          );
      await t.pumpAndSettle();
      await capture(t, root, 'font-card-detail');
    },
  );
}
