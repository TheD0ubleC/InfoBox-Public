import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/entries/fields.dart';
import 'package:infobox/main.dart';

import 'support.dart';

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

  testWidgets('all three categories reorder, save and restore their default', (
    t,
  ) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = testController();
    await c.unlock();
    final kindEntries = <EntryKind, List<VaultEntry>>{
      for (final kind in EntryKind.values)
        kind: [
          for (var i = 1; i <= 3; i++)
            VaultEntry(
              id: uuid.v4(),
              revision: uuid.v4(),
              kind: kind,
              updatedAt: DateTime.utc(2026, 11, 28, 12, 4 - i),
              fields: {
                'name': '${kindLabel(kind)} ${['甲', '乙', '丙'][i - 1]}',
                if (kind == EntryKind.phone) ...{
                  'deadline': '2029-03-0$i',
                  'countryCode': 'JP',
                  'nationalNumber': '000000000',
                },
                if (kind == EntryKind.email)
                  'address': 'example@example.invalid',
                if (kind == EntryKind.card) 'bank': '示例机构',
              },
            ),
        ],
    };
    await c.commit(
      Vault(entries: kindEntries.values.expand((e) => e).toList()),
    );
    final boundary = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: InfoBoxApp(controller: c, preview: false),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('sort_entries')), findsNothing);
    for (final kind in EntryKind.values) {
      final [a, b, d] = kindEntries[kind]!;
      await t.tap(find.text(kindLabel(kind)));
      await t.pumpAndSettle();
      final sort = find.byKey(const ValueKey('sort_entries'));
      await t.tap(sort);
      await t.pumpAndSettle();
      Finder handle(VaultEntry e) =>
          find.byKey(ValueKey('order_handle_${e.id}'));
      final drag = await t.startGesture(t.getCenter(handle(d)));
      await drag.moveBy(const Offset(0, -24));
      await t.pump(const Duration(milliseconds: 180));
      await drag.moveTo(t.getCenter(handle(a)) + const Offset(0, 8));
      await t.pump(const Duration(milliseconds: 350));
      await drag.up();
      await t.pumpAndSettle();
      expect(t.getCenter(handle(d)).dy, lessThan(t.getCenter(handle(a)).dy));
      if (kind == EntryKind.email) {
        await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/review/v11').create(recursive: true);
          await File('build/review/v11/email-order.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      expect(c.vault!.entryOrder[kind], [d.id, a.id, b.id]);
      Finder row(VaultEntry e) => kind == EntryKind.card
          ? find.byKey(ValueKey('card_entry_${e.id}'))
          : find.text(e.title);
      expect(t.getTopLeft(row(d)).dy, lessThan(t.getTopLeft(row(a)).dy));
    }
    final [a, b, d] = kindEntries[EntryKind.phone]!;
    await t.tap(find.byKey(const ValueKey('sort_entries')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('order_handle_${d.id}')));
    await t.pumpAndSettle();
    await t.tap(find.text('下移'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(c.vault!.entryOrder[EntryKind.phone], [d.id, a.id, b.id]);
    await t.tap(find.byKey(const ValueKey('sort_entries')));
    await t.pumpAndSettle();
    await t.tap(find.text('恢复默认顺序'));
    await t.pumpAndSettle();
    await t.tap(find.text('完成'));
    await t.pumpAndSettle();
    expect(c.vault!.entryOrder[EntryKind.phone], isNull);
    expect(c.vault!.orderedEntries(kind: EntryKind.phone).map((e) => e.id), [
      a.id,
      b.id,
      d.id,
    ]);
    expect(t.takeException(), isNull);
  });
}
