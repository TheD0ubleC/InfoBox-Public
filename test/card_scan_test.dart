import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/core/card_scan.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/core/platform_card_scan.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/main.dart';

import 'support.dart';

// These candidates have a zero prefix and cannot be an issued card number.
String _candidate(int digit, [int length = 16]) =>
    '${'0' * (length - 3)}$digit$digit${(10 - (3 * digit) % 10) % 10}';

String _group(String digits) => List.generate((digits.length + 3) ~/ 4, (i) {
  final start = i * 4;
  return digits.substring(start, (start + 4).clamp(0, digits.length));
}).join(' ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixtures = Platform.environment['INFOBOX_CARD_OCR_FIXTURES'];
  if (fixtures != null) {
    final samples = jsonDecode(File(fixtures).readAsStringSync()) as List;
    if (samples.isEmpty) throw StateError('No Apple Vision fixtures were run');
    for (final sample in samples.cast<Map<String, dynamic>>()) {
      test('Apple Vision fixture: ${sample['name']}', () {
        final scanned = CardScanFields.fromLines(
          (sample['lines'] as List).cast<String>(),
        );
        expect(scanned.number, sample['number']);
        expect(scanned.expiry, sample['expiry']);
        expect(scanned.holder, sample['holder']);
        expect(scanned.numberChecksumValid, sample['checksum']);
      });
    }
  }
  setUpAll(() async {
    await (FontLoader(
      'InfoBox Sans',
    )..addFont(rootBundle.load('assets/fonts/NotoSansSC.ttf'))).load();
    await (FontLoader(
      'InfoBox Mono',
    )..addFont(rootBundle.load('assets/fonts/JetBrainsMono.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  test(
    'scanner normalizes number groups and reads only labelled cardholder names',
    () {
      final number = _candidate(2);
      final fullwidth = String.fromCharCodes(
        _group(number).runes.map((r) => r == 32 ? 0x3000 : r + 0xfee0),
      );
      final result = CardScanFields.fromLines([
        'CARD NO: $fullwidth',
        'VALID FROM 10/22   VALID THRU 04/2030',
        'CARDHOLDER',
        'ALEX EXAMPLE',
        'CVV ${'0' * 3}',
      ]);
      expect(result.fields, {
        'number': number,
        'expiry': '04/30',
        'holder': 'ALEX EXAMPLE',
      });
      expect(result.numberChecksumValid, true);
      expect(CardScanFields.fromLines(['ALEX EXAMPLE']).fields, isEmpty);
    },
  );

  test(
    'a unique invalid checksum is marked and an unambiguous valid number wins',
    () {
      final valid = _candidate(1, 15);
      final invalid = '${valid.substring(0, valid.length - 1)}0';
      final failed = CardScanFields.fromLines([_group(invalid)]);
      expect(failed.number, invalid);
      expect(failed.numberChecksumValid, false);
      final mixed = CardScanFields.fromLines([_group(invalid), _group(valid)]);
      expect(mixed.number, valid);
      expect(mixed.numberChecksumValid, true);
      expect(CardScanFields.fromLines([valid, _candidate(2)]).number, isNull);
      expect(CardScanFields.fromLines([invalid, '1' * 19]).number, isNull);
      expect(CardScanFields.fromLines(['0' * 20]).fields, isEmpty);
    },
  );

  test('expiry or security code beside the card number stays separate', () {
    final number = _candidate(2);
    final expiry = CardScanFields.fromLines(['${_group(number)} 12/31']);
    expect(expiry.number, number);
    expect(expiry.numberChecksumValid, true);
    expect(expiry.expiry, '12/31');
    final wideGap = CardScanFields.fromLines([
      '${_group(number)}   ${'0' * 3}',
    ]);
    expect(wideGap.fields, {'number': number});
    expect(wideGap.numberChecksumValid, true);
  });

  test('card labels, support numbers and decorative words stay distinct', () {
    final card = _candidate(2), phone = _candidate(3, 13);
    final result = CardScanFields.fromLines([
      'EXAMPLE BANK',
      'TEL ${_group(phone)}    CARD NO: ${_group(card)}',
      'WORLD DEBIT',
      'EXP 09/32',
      'ALEX EXAMPLE',
      'CUSTOMER SERVICE',
      _group(phone),
    ]);
    expect(result.fields, {
      'number': card,
      'expiry': '09/32',
      'holder': 'ALEX EXAMPLE',
    });
    expect(CardScanFields.fromLines(['TEL +${_group(phone)}']).number, isNull);
    expect(
      CardScanFields.fromLines([_group(phone), 'CARD NUMBER', _group(card)])
          .number,
      card,
    );
    expect(
      CardScanFields.fromLines([_group(card), 'ALEX EXAMPLE', 'JAMIE SAMPLE'])
          .holder,
      isNull,
    );
  });

  test('live capture waits for a consistent checksum-valid number', () {
    final capture = LiveCardCapture();
    final first = _candidate(1), second = _candidate(2);
    final invalid = '${second.substring(0, second.length - 1)}0';
    CardScanFields? at(
      int ms,
      String number, [
      List<String> auxiliary = const [],
    ]) => capture.observe([
      _group(number),
      ...auxiliary,
    ], Duration(milliseconds: ms));
    expect(at(0, first), isNull);
    expect(at(160, invalid), isNull);
    expect(at(320, first), isNull);
    expect(at(480, second, ['EXP 01/30']), isNull);
    expect(at(650, second, ['EXP 09/32', 'NAME: ALEX EXAMPLE']), isNull);
    expect(at(820, second, ['NAME: ALEX EXAMPLE']), isNull);
    expect(at(1000, second, ['EXP 09/32']), isNull);
    final result = at(1240, second, ['EXP 09/32']);
    expect(result?.fields, {'number': second, 'holder': 'ALEX EXAMPLE'});
    expect(result?.numberChecksumValid, isTrue);
  });

  test(
    'repeated live readings complete automatically and stale ones expire',
    () {
      final capture = LiveCardCapture();
      final number = _candidate(4);
      CardScanFields? at(int ms) => capture.observe([
        _group(number),
        'EXP 09/32',
      ], Duration(milliseconds: ms));
      expect(at(0), isNull);
      expect(at(170), isNull);
      expect(at(920), isNull);
      expect(at(1090), isNull);
      expect(at(1260)?.fields, {'number': number, 'expiry': '09/32'});
    },
  );

  test(
    'expiry prefers labels and excludes issue dates and dates with a day',
    () {
      expect(
        CardScanFields.fromLines(['MEMBER SINCE', '06/18', '有效期至', '2/2024'])
            .expiry,
        '02/24',
      );
      expect(CardScanFields.fromLines(['07/20', '08/29']).expiry, isNull);
      expect(
        CardScanFields.fromLines(['12/31/2032', '2008-08-30']).expiry,
        isNull,
      );
      expect(CardScanFields.fromLines(['13/25', '10/30']).expiry, '10/30');
    },
  );

  Future<void> openEditor(
    WidgetTester t,
    CardScanLoader scanner, {
    GlobalKey? boundary,
  }) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = testController();
    await c.unlock();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: InfoBoxApp(controller: c, preview: false),
      ),
    );
    await t.pumpAndSettle();
    t
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          InfoRoute<void>(
            builder: (_) => EntryEditor(
              controller: c,
              kind: EntryKind.card,
              cardScanner: scanner,
            ),
          ),
        );
    await t.pumpAndSettle();
  }

  Finder field(String key) => find.byKey(ValueKey('field_$key'));
  String value(WidgetTester t, String key) =>
      t.widget<CupertinoTextField>(field(key)).controller!.text;

  Future<void> start(WidgetTester t, String source) async {
    final action = find.byKey(const ValueKey('scan_card'));
    if (action.evaluate().isEmpty) {
      final list = find
          .descendant(
            of: find.byKey(const ValueKey('editor_tab_0')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(action, -240, scrollable: list);
    } else {
      await t.ensureVisible(action);
    }
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pumpAndSettle();
    await t.tap(find.text(source));
  }

  testWidgets(
    'scan warns about checksum and applies candidates only after confirming',
    (t) async {
      final boundary = GlobalKey();
      final good = _candidate(2);
      final bad = '${good.substring(0, good.length - 1)}0';
      var lines = [_group(bad), 'EXP 09/30', 'NAME ON CARD: EXAMPLE PERSON'];
      final sources = <CardScanSource>[];
      await openEditor(t, (source) async {
        sources.add(source);
        return lines;
      }, boundary: boundary);
      for (final item in {'expiry': '10/29', 'cvv': '0' * 3}.entries) {
        await t.ensureVisible(field(item.key));
        await t.pumpAndSettle();
        await t.enterText(field(item.key), item.value);
      }
      await start(t, '从相册选择');
      await t.pumpAndSettle();
      expect(find.text('卡号校验未通过，请核对。'), findsOneWidget);
      expect(find.text(_group(bad)), findsOneWidget);
      expect(value(t, 'number'), isEmpty);
      await t.runAsync(() async {
        final frame =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final png = await frame.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/review/v12').create(recursive: true);
        await File('build/review/v12/scan-review.png')
            .writeAsBytes(png!.buffer.asUint8List());
        frame.dispose();
      });
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(value(t, 'number'), isEmpty);
      lines = [_group(good), 'EXP 09/30', 'NAME ON CARD: EXAMPLE PERSON'];
      await start(t, '实时扫描');
      await t.pumpAndSettle();
      expect(find.text('卡号校验未通过，请核对。'), findsNothing);
      expect(find.text(_group(good)), findsOneWidget);
      await t.tap(find.text('填入空白项'));
      await t.pumpAndSettle();
      expect(value(t, 'number'), good);
      expect(value(t, 'holder'), 'EXAMPLE PERSON');
      expect(value(t, 'expiry'), '10/29');
      expect(value(t, 'cvv'), '0' * 3);
      await start(t, '拍照');
      await t.pumpAndSettle();
      await t.tap(find.text('替换已填项'));
      await t.pumpAndSettle();
      expect(value(t, 'expiry'), '09/30');
      expect(sources, [
        CardScanSource.photos,
        CardScanSource.live,
        CardScanSource.camera,
      ]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('scan result is discarded if the editor was closed', (t) async {
    final pending = Completer<List<String>?>();
    await openEditor(t, (_) => pending.future);
    await start(t, '拍照');
    await t.pump(const Duration(milliseconds: 400));
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    pending.complete([_candidate(1)]);
    await t.pumpAndSettle();
    expect(find.text('识别结果'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
