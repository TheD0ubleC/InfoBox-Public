import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/display_preferences.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/cards/card_packs.dart';
import 'package:infobox/features/cards/gallery.dart';
import 'package:infobox/features/entries/detail.dart';
import 'package:infobox/main.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await Future.wait([
      for (final (name, path) in [
        ('InfoBox Sans', 'assets/fonts/NotoSansSC.ttf'),
        (
          'packages/cupertino_icons/CupertinoIcons',
          'packages/cupertino_icons/assets/CupertinoIcons.ttf',
        ),
      ])
        (FontLoader(name)..addFont(rootBundle.load(path))).load(),
    ]);
  });

  testWidgets(
    'issuer, network and type groups work with animated stacks and packs',
    (t) async {
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final c = testController();
      await c.unlock();
      final [a, b, d] = [
        for (final (name, bank, network, type, color) in [
          ('蓝色示例卡', '示例机构', 'visa', '信用卡', 0xff283e67),
          ('绿色示例卡', ' 示例机构 ', 'Visa', '借记卡', 0xff265950),
          ('浅色示例卡', '另一家机构', 'Mastercard', '信用卡', 0xffe9e2d2),
        ])
          VaultEntry.create(EntryKind.card, {
            'name': name,
            'bank': bank,
            'network': network,
            'cardType': type,
            'cardDesign': CardDesign(
              background: color,
              lightText: color != 0xffe9e2d2,
            ).encode(),
          }),
      ];
      await c.commit(Vault(entries: [a, b, d], theme: 'dark'));
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: InfoBoxApp(controller: c, preview: false),
        ),
      );
      await t.pumpAndSettle();
      Finder card(VaultEntry entry) =>
          find.byKey(ValueKey('card_entry_${entry.id}'));
      Finder stack(String id) => find.byKey(ValueKey('card_stack_$id'));
      NavigatorState nav() => t.state<NavigatorState>(find.byType(Navigator));
      Future<void> pop() async {
        nav().pop();
        await t.pumpAndSettle();
      }

      Future<void> settings() async {
        await t.tap(find.byIcon(CupertinoIcons.gear_alt));
        await t.pumpAndSettle();
      }

      Future<void> choose(String key, String label) async {
        final row = find.byKey(ValueKey(key));
        await t.ensureVisible(row);
        await t.pumpAndSettle();
        await t.tap(row);
        await t.pumpAndSettle();
        await t.tap(
          find.descendant(
            of: find.byType(CupertinoActionSheetAction),
            matching: find.text(label),
          ),
        );
        await t.pumpAndSettle();
      }

      Future<void> picture(String filename) async {
        await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/review/v13').create(recursive: true);
          await File('build/review/v13/$filename.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      expect(c.vault!.display.cardGrouping, CardGrouping.issuer);
      expect(c.vault!.display.stackScope, CardStackScope.all);
      expect(c.vault!.display.cardStack, CardStackStyle.wallet);
      expect(card(a), findsOneWidget);
      final cards = c.vault!.orderedEntries(kind: EntryKind.card);
      expect(t.getSize(card(cards.first)).height, lessThan(70));
      expect(t.getSize(card(cards.last)).height, greaterThan(200));
      await picture('all-stack');
      await t.tap(card(cards.first));
      await t.pumpAndSettle();
      expect(
        t.widget<EntryDetail>(find.byType(EntryDetail)).id,
        cards.first.id,
      );
      expect(find.byType(CardGroupPage), findsNothing);
      await pop();
      await settings();
      await choose('card_stack_scope_setting', '按分组堆叠');
      await choose('card_stack_setting', '钱包');
      await choose('card_stack_opening_setting', '原地展开');
      await choose('default_page_setting', '银行卡');
      await pop();
      final issuerStack = stack('issuer:示例机构');
      expect(issuerStack, findsOneWidget);
      expect(find.text('示例机构'), findsWidgets);
      expect(find.text(a.title), findsNothing);
      expect(card(a), findsNothing);
      await t.tap(issuerStack);
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      final itemTransition = find
          .ancestor(of: card(a), matching: find.byType(SizeTransition))
          .first;
      final midHeight = t.getSize(itemTransition).height;
      expect(midHeight, greaterThan(0));
      await t.pumpAndSettle();
      expect(find.byType(CardGroupPage), findsNothing);
      expect(card(a), findsOneWidget);
      expect(card(b), findsOneWidget);
      expect(t.getSize(itemTransition).height, greaterThan(midHeight));
      await picture('issuer-inline');
      await t.tap(issuerStack);
      await t.pumpAndSettle();
      expect(card(a), findsNothing);
      await settings();
      await choose('card_grouping_setting', '按卡类型');
      await choose('card_stack_opening_setting', '进入新页面');
      await pop();
      expect(stack('cardType:信用卡'), findsOneWidget);
      expect(find.text('借记卡'), findsOneWidget);
      await settings();
      await choose('card_grouping_setting', '按卡组织');
      await pop();
      expect(stack('network:visa'), findsOneWidget);
      expect(card(a), findsNothing);
      await picture('network-stacks');
      await t.tap(stack('network:visa'));
      await t.pumpAndSettle();
      expect(find.byType(CardGroupPage), findsOneWidget);
      expect(card(a), findsOneWidget);
      expect(card(b), findsOneWidget);
      await pop();
      for (final style in [
        CardStackStyle.compact,
        CardStackStyle.offset,
        CardStackStyle.fan,
      ]) {
        final v = c.vault!;
        await c.commit(v.copy(display: v.display.copy(cardStack: style)));
        await t.pumpAndSettle();
        expect(stack('network:visa'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await picture('fan-stacks');

      await settings();
      await choose('card_grouping_setting', '手动收纳包');
      await t.tap(find.byKey(const ValueKey('manage_card_packs')));
      await t.pumpAndSettle();
      expect(find.byType(CardPacksPage), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('add_card_pack')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('card_pack_name')), '旅行收纳');
      for (final member in [a, d]) {
        await t.tap(find.byKey(ValueKey('pack_card_${member.id}')));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      final pack = c.vault!.cardPacks.single;
      expect(pack.cards, unorderedEquals([a.id, d.id]));
      await pop();
      await pop();
      expect(stack('pack:${pack.id}'), findsOneWidget);
      expect(find.text('未分组'), findsOneWidget);
      await picture('manual-packs');

      await settings();
      await choose('card_grouping_setting', '不分组');
      await choose('card_stack_setting', '不堆叠');
      expect(c.vault!.cardPacks.single.id, pack.id);
      await pop();
      expect(stack('pack:${pack.id}'), findsNothing);
      expect(find.text('旅行收纳'), findsNothing);
      c.lock();
      await c.unlock();
      await t.pumpAndSettle();
      expect(find.byKey(const PageStorageKey('category_1')), findsOneWidget);
      expect(c.vault!.display.startPage, HomeCategory.card);
      expect(c.vault!.cardPacks.single.cards, unorderedEquals([a.id, d.id]));
      await settings();
      await t.tap(find.byKey(const ValueKey('manage_card_packs')));
      await t.pumpAndSettle();
      final packRow = find.byKey(ValueKey('card_pack_${pack.id}'));
      await t.tap(packRow);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('card_pack_name')), '备用收纳');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(c.vault!.cardPacks.single.name, '备用收纳');
      await t.tap(packRow);
      await t.pumpAndSettle();
      await t.tap(find.text('删除收纳包'));
      await t.pumpAndSettle();
      await t.tap(find.text('确认'));
      await t.pumpAndSettle();
      expect(c.vault!.cardPacks, isEmpty);
      expect(
        c.vault!.active.map((entry) => entry.id),
        unorderedEquals([a.id, b.id, d.id]),
      );
      expect(t.takeException(), isNull);
    },
  );
}
