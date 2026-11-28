import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/card_network.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/cards/card_face.dart';
import 'package:infobox/features/cards/network_logo.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/main.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  void size(WidgetTester t, [Size size = const Size(482, 984)]) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  setUpAll(() async {
    for (final (name, path) in [
      ('InfoBox Sans', 'assets/fonts/NotoSansSC.ttf'),
      ('InfoBox Serif', 'assets/fonts/NotoSerifSC.ttf'),
      ('InfoBox Mono', 'assets/fonts/JetBrainsMono.ttf'),
      (
        'packages/cupertino_icons/CupertinoIcons',
        'packages/cupertino_icons/assets/CupertinoIcons.ttf',
      ),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(path))).load();
    }
  });

  test('legacy typography and new style overrides survive serialization', () {
    final legacy =
        jsonDecode(const CardDesign().encode()) as Map<String, dynamic>;
    for (final key in ['weight', 'italic', 'logoStyle', 'logoSize']) {
      legacy.remove(key);
    }
    for (final e in legacy['elements']) {
      (e as Map).remove('italic');
    }
    final old = CardDesign.decode(jsonEncode(legacy));
    expect(old.logoStyle, CardLogoStyle.transparent);
    expect(
      CardDesign.decode(old.copy(logoStyle: CardLogoStyle.original).encode())
          .logoStyle,
      CardLogoStyle.original,
    );
    expect(old.weightFor(old.element(CardField.network)), 600);
    expect(old.weightFor(old.element(CardField.number)), 400);
    expect(old.italicFor(old.element(CardField.number)), false);
    final d = old
        .copy(
          weight: 700,
          italic: true,
          logoStyle: CardLogoStyle.outlined,
          logoSize: 48,
        )
        .update(old.element(CardField.holder).copy(weight: 400, italic: false));
    final restored = CardDesign.decode(d.encode());
    expect(restored.weightFor(restored.element(CardField.number)), 700);
    expect(restored.italicFor(restored.element(CardField.number)), true);
    expect(restored.weightFor(restored.element(CardField.holder)), 400);
    expect(restored.italicFor(restored.element(CardField.holder)), false);
    expect(restored.logoStyle, CardLogoStyle.outlined);
    expect(restored.logoSize, 48);
    final follow = restored
        .element(CardField.holder)
        .copy(inheritWeight: true, inheritItalic: true);
    expect(restored.weightFor(follow), 700);
    expect(restored.italicFor(follow), true);
    for (final (key, value) in [
      ('weight', 900),
      ('logoStyle', 'invented'),
      ('logoSize', 100),
    ]) {
      final bad = jsonDecode(d.encode()) as Map;
      bad[key] = value;
      expect(() => CardDesign.decode(jsonEncode(bad)), throwsFormatException);
    }
  });

  test(
    'six real network vector assets are local and alias selection is explicit',
    () async {
      for (final network in CardNetwork.values) {
        final transparentSvg = await rootBundle.loadString(
          network.transparentAsset,
        );
        expect(transparentSvg, contains('<svg'));
        expect(transparentSvg, contains('<path'));
        expect(
          RegExp(
            r'<(?:\w+:)?(?:text|image|script|style|foreignObject)\b',
            caseSensitive: false,
          ).hasMatch(transparentSvg),
          false,
        );
        final svg = await rootBundle.loadString(network.asset);
        expect(svg, contains('<svg'));
        expect(svg, contains('<path'));
        expect(
          RegExp(
            r'<(?:\w+:)?(?:text|image|script|style|foreignObject)\b',
            caseSensitive: false,
          ).hasMatch(svg),
          false,
        );
        expect(cardNetwork(network.label), network);
      }
      expect(cardNetwork(' American Express '), CardNetwork.amex);
      expect(cardNetwork('UnionPay'), CardNetwork.unionpay);
      expect(cardNetwork('Mastercard-like'), isNull);
      expect(cardNetwork('其他'), isNull);
    },
  );

  Future<void> capture(
    WidgetTester t,
    GlobalKey root,
    String name, {
    String version = 'v5',
  }) async {
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final img =
          await (root.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/review/$version').create(recursive: true);
      await File('build/review/$version/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      img.dispose();
    });
  }

  testWidgets(
    'transparent logos contain real transparent pixels and render on colored card faces',
    (t) async {
      size(t, const Size(860, 1000));
      for (final network in CardNetwork.values) {
        final key = GlobalKey();
        await t.pumpWidget(
          CupertinoApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: NetworkLogo(network: network, height: 96),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final decoration =
            t
                    .widget<Container>(
                      find
                          .descendant(
                            of: find.byType(NetworkLogo),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration;
        expect(decoration.color, isNull);
        await t.runAsync(() async {
          final img =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = (await img.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          var transparent = 0, ink = 0;
          for (var i = 3; i < bytes.lengthInBytes; i += 4) {
            final alpha = bytes.getUint8(i);
            if (alpha == 0) transparent++;
            if (alpha > 127) ink++;
          }
          final pixels = img.width * img.height;
          expect(transparent / pixels, greaterThan(.02), reason: network.name);
          expect(ink / pixels, greaterThan(.05), reason: network.name);
          img.dispose();
        });
        expect(t.takeException(), isNull);
      }
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: CupertinoApp(
            debugShowCheckedModeBanner: false,
            home: CupertinoPageScaffold(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 20,
                  children: [
                    for (final network in CardNetwork.values)
                      SizedBox(
                        width: 395,
                        child: CardFace(
                          entry: VaultEntry.create(EntryKind.card, {
                            'network': network.label,
                            'bank': '旅行银行',
                            'holder': 'ALEX EXAMPLE',
                            'expiry': '12/30',
                          }),
                          design: CardDesign(
                            background:
                                CardNetwork.values.indexOf(network).isEven
                                ? 0xffe5e9ef
                                : 0xff32483f,
                            lightText: CardNetwork.values
                                .indexOf(network)
                                .isOdd,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await capture(t, root, 'transparent-network-artwork', version: 'v6');
    },
  );

  testWidgets(
    'all six network logos render as SVG and text styles reach the canvas',
    (t) async {
      size(t, const Size(860, 1000));
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: CupertinoApp(
            theme: const CupertinoThemeData(brightness: Brightness.dark),
            home: CupertinoPageScaffold(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 20,
                  children: [
                    for (final network in CardNetwork.values)
                      SizedBox(
                        width: 395,
                        child: CardFace(
                          entry: VaultEntry.create(EntryKind.card, {
                            'network': network.label,
                            'bank': '旅行银行',
                            'holder': 'ALEX EXAMPLE',
                            'expiry': '12/30',
                          }),
                          design: const CardDesign(
                            weight: 700,
                            italic: true,
                            logoStyle: CardLogoStyle.rounded,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(NetworkLogo), findsNWidgets(6));
      expect(find.byType(SvgPicture), findsNWidgets(6));
      for (final network in CardNetwork.values) {
        expect(find.text(network.label), findsNothing);
      }
      final text = t.widget<Text>(find.text('旅行银行').first).style!;
      expect(text.fontWeight, FontWeight.w700);
      expect(text.fontStyle, FontStyle.italic);
      expect(text.fontVariations!.single.value, 700);
      await capture(t, root, 'network-artwork');
    },
  );

  testWidgets(
    'free card and text colors preview and persist in the existing vault',
    (t) async {
      size(t);
      final c = testController();
      await c.unlock();
      final entry = VaultEntry.create(EntryKind.card, {
        'name': '旅行卡',
        'bank': '旅行银行',
        'network': 'Mastercard',
        'number': List.filled(16, '0').join(),
      });
      await c.saveEntry(entry);
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: InfoBoxApp(controller: c),
        ),
      );
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(
        InfoRoute<void>(
          builder: (_) =>
              EntryEditor(controller: c, kind: entry.kind, entry: entry),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('卡面布局'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('card_color_background')));
      await t.pumpAndSettle();
      final hex = find.byKey(const ValueKey('card_color_hex'));
      final plane = find.byKey(const ValueKey('card_color_plane'));
      final faceBackground = find
          .descendant(
            of: find.byType(CardFace),
            matching: find.byType(ColoredBox),
          )
          .first;
      Color backgroundColor() => t.widget<ColoredBox>(faceBackground).color;
      await t.enterText(hex, '#205E62');
      await t.pumpAndSettle();
      expect(backgroundColor(), const Color(0xff205e62));
      await t.tapAt(t.getCenter(plane) + const Offset(80, 14));
      await t.pumpAndSettle();
      expect(backgroundColor(), isNot(const Color(0xff205e62)));
      await t.enterText(hex, 'broken');
      await t.pumpAndSettle();
      expect(find.text('输入 3 或 6 位十六进制色值'), findsOneWidget);
      await t.enterText(hex, '205e62');
      await t.pumpAndSettle();
      expect(backgroundColor(), const Color(0xff205e62));
      await t.tap(find.byKey(const ValueKey('card_color_text')));
      await t.pumpAndSettle();
      await t.enterText(hex, '#FDB');
      await t.pumpAndSettle();
      expect(
        t.widget<Text>(find.text('旅行银行')).style!.color,
        const Color(0xffffddbb),
      );
      expect(find.byType(NetworkLogo), findsOneWidget);
      await capture(t, root, 'custom-card-colors', version: 'v10');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      final saved = CardDesign.decode(
        c.vault!.active.single.value('cardDesign'),
      );
      expect(saved.background, 0xff205e62);
      expect(saved.resolvedTextColor, 0xffffddbb);
    },
  );

  testWidgets(
    'editor previews and persists bold italic and logo presentation',
    (t) async {
      size(t);
      final c = testController();
      await c.unlock();
      final entry = VaultEntry.create(EntryKind.card, {
        'name': '旅行卡',
        'bank': '旅行银行',
        'network': 'Mastercard',
        'number': List.filled(16, '0').join(),
        'holder': 'ALEX EXAMPLE',
        'expiry': '12/30',
      });
      await c.saveEntry(entry);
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
              builder: (_) => EntryEditor(
                controller: c,
                kind: EntryKind.card,
                entry: entry,
              ),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.text('卡面布局'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('card_weight_picker')));
      await t.pumpAndSettle();
      await capture(t, root, 'weight-picker');
      await t.tap(find.text('粗体 1234'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('card_italic')));
      await t.pumpAndSettle();
      final bankText = t.widget<Text>(find.text('旅行银行')).style!;
      expect(bankText.fontWeight, FontWeight.w700);
      expect(bankText.fontStyle, FontStyle.italic);
      await capture(t, root, 'bold-italic-preview');
      // Select the real logo directly on the fixed card canvas.
      await t.tap(find.byKey(const ValueKey('card_field_network')));
      await t.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('editor_tab_1')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('logo_style_outlined')),
        130,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('logo_style_outlined')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<NetworkLogo>(
              find.descendant(
                of: find.byType(CardFace),
                matching: find.byType(NetworkLogo),
              ),
            )
            .style,
        CardLogoStyle.outlined,
      );
      await t.tap(find.byKey(const ValueKey('logo_style_transparent')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<NetworkLogo>(
              find.descendant(
                of: find.byType(CardFace),
                matching: find.byType(NetworkLogo),
              ),
            )
            .style,
        CardLogoStyle.transparent,
      );
      await capture(t, root, 'transparent-logo-editor', version: 'v6');
      expect(find.byKey(const ValueKey('field_font_picker')), findsNothing);
      await capture(t, root, 'logo-styles-editor');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      c.lock();
      await c.unlock();
      final restored = CardDesign.decode(
        c.vault!.active.single.value('cardDesign'),
      );
      expect(restored.weight, 700);
      expect(restored.italic, true);
      expect(restored.logoStyle, CardLogoStyle.transparent);
      expect(c.vault!.active.single.value('network'), 'Mastercard');
      await t.pumpAndSettle();
      await capture(t, root, 'saved-card');
    },
  );
}
