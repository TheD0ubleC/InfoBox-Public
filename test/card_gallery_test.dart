import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/display_preferences.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/cards/card_face.dart';
import 'package:infobox/features/cards/card_packs.dart';
import 'package:infobox/features/cards/gallery.dart';
import 'package:infobox/features/cards/wallet_deck.dart';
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
          await Directory('build/review/wallet').create(recursive: true);
          await File('build/review/wallet/$filename.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      expect(c.vault!.display.cardGrouping, CardGrouping.issuer);
      expect(c.vault!.display.stackScope, CardStackScope.all);
      expect(c.vault!.display.cardStack, CardStackStyle.wallet);
      expect(card(a), findsOneWidget);
      final cards = c.vault!.orderedEntries(kind: EntryKind.card);
      Finder face(VaultEntry entry) =>
          find.descendant(of: card(entry), matching: find.byType(CardFace));
      final firstFace = t.element(face(cards.first));
      final secondTop = t.getTopLeft(card(cards[1])).dy;
      final firstRect = t.getRect(card(cards.first));
      expect(
        firstRect.width / firstRect.height,
        closeTo(CardFace.aspectRatio, .01),
      );
      expect(firstRect.bottom, greaterThan(secondTop));
      expect(find.text(cards.first.title), findsNothing);
      expect(find.text(cards.first.value('bank')), findsWidgets);
      await picture('all-stack');
      await t.tapAt(firstRect.topLeft + const Offset(35, 20));
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      final midTop = t.getTopLeft(card(cards[1])).dy;
      expect(midTop, greaterThan(secondTop));
      expect(t.getTopLeft(card(cards.first)).dy, lessThan(firstRect.top));
      expect(t.element(face(cards.first)), same(firstFace));
      await picture('all-opening');
      await t.pumpAndSettle();
      expect(t.getTopLeft(card(cards[1])).dy, greaterThan(midTop));
      expect(
        t.getTopLeft(card(cards[1])).dy,
        greaterThan(t.getBottomLeft(card(cards.first)).dy),
      );
      expect(find.byType(EntryDetail), findsNothing);
      await picture('all-open');
      await t.tap(card(cards.first));
      await t.pumpAndSettle();
      expect(
        t.widget<EntryDetail>(find.byType(EntryDetail)).id,
        cards.first.id,
      );
      expect(find.byType(CardGroupPage), findsNothing);
      await pop();
      await t.tap(find.bySemanticsLabel('收起卡片'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(card(cards[1])).dy, closeTo(secondTop, .1));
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
      final members = cards
          .where((item) => item.id == a.id || item.id == b.id)
          .toList();
      final faceBefore = t.element(face(members.last));
      final closedY = t.getTopLeft(card(members.last)).dy;
      await t.tap(issuerStack);
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      final midY = t.getTopLeft(card(members.last)).dy;
      expect(midY, greaterThan(closedY));
      await t.pumpAndSettle();
      expect(find.byType(CardGroupPage), findsNothing);
      expect(card(a), findsOneWidget);
      expect(card(b), findsOneWidget);
      expect(t.getTopLeft(card(members.last)).dy, greaterThan(midY));
      expect(t.element(face(members.last)), same(faceBefore));
      await picture('issuer-inline');
      await t.tap(issuerStack);
      await t.pumpAndSettle();
      expect(t.getTopLeft(card(members.last)).dy, closeTo(closedY, .1));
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
      expect(card(a), findsOneWidget);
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

  testWidgets(
    'art stays attached through retargeting, scrolling and reduced motion',
    (t) async {
      t.view.physicalSize = const Size(430, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      // Coloured corner markers make this a disposable image fixture, not a card design.
      final art = img.Image(width: 160, height: 101);
      img.fill(art, color: img.ColorRgb8(24, 50, 70));
      img.fillRect(
        art,
        x1: 0,
        y1: 0,
        x2: 30,
        y2: 26,
        color: img.ColorRgb8(220, 140, 90),
      );
      img.fillRect(
        art,
        x1: 130,
        y1: 76,
        x2: 159,
        y2: 100,
        color: img.ColorRgb8(120, 205, 165),
      );
      final bytes = img.encodePng(art);
      final design = CardDesign(
        elements: [for (final e in CardDesign.defaults) e.copy(visible: false)],
      ).encode();
      final cards = List.generate(
        120,
        (i) => VaultEntry.create(EntryKind.card, {
          'name': '样本 $i',
          'bank': '虚构机构',
          'cardDesign': design,
        }).edit(imageId: 'art'),
      );
      final vault = Vault(entries: cards, assets: {'art': bytes});
      String? selected;
      bool reduced = false;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      late StateSetter update;
      await t.pumpWidget(
        CupertinoApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: CustomScrollView(
                  controller: scroll,
                  slivers: [
                    WalletDeck(
                      cards: cards,
                      vault: vault,
                      selectedId: selected,
                      onCollapse: (_) => update(() => selected = null),
                      onCardTap: (card) => update(() => selected = card.id),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder tile(int i) => find.byKey(ValueKey('card_entry_${cards[i].id}'));
      Finder artwork(int i) =>
          find.descendant(of: tile(i), matching: find.byType(CroppedImage));
      Future<void> tapEdge(int i) =>
          t.tapAt(t.getTopLeft(tile(i)) + const Offset(32, 19));
      expect(find.byType(CardFace).evaluate().length, lessThan(25));
      expect(find.byType(Text), findsNothing);
      final imageElement = t.element(artwork(1));
      final imageRect = t.getRect(artwork(1));
      expect(
        imageRect.height,
        closeTo(imageRect.width / CardFace.aspectRatio, .01),
      );
      await tapEdge(1);
      await t.pump();
      await t.pump(const Duration(milliseconds: 95));
      final before = t.getTopLeft(tile(2));
      await tapEdge(2);
      await t.pump();
      expect(t.getTopLeft(tile(2)), before);
      await t.pumpAndSettle();
      expect(t.element(artwork(1)), same(imageElement));
      expect(t.getRect(artwork(1)).size, imageRect.size);
      expect(t.getBottomLeft(tile(2)).dy, lessThan(t.getTopLeft(tile(3)).dy));
      expect(find.byType(Text), findsNothing);
      scroll.jumpTo(4400);
      await t.pumpAndSettle();
      expect(tile(1), findsNothing);
      expect(find.byType(CardFace).evaluate().length, lessThan(28));
      update(() => reduced = true);
      await t.pump();
      final nearBottom = List.generate(cards.length, (i) => i).lastWhere(
        (i) => tile(i).evaluate().isNotEmpty && t.getTopLeft(tile(i)).dy < 612,
      );
      await tapEdge(nearBottom);
      await t.pump();
      await t.pump();
      expect(selected, cards[nearBottom].id);
      expect(t.getTopLeft(tile(nearBottom)).dy, greaterThanOrEqualTo(0));
      expect(t.getBottomLeft(tile(nearBottom)).dy, lessThanOrEqualTo(597));
      expect(
        t.getTopLeft(tile(nearBottom + 1)).dy -
            t.getBottomLeft(tile(nearBottom)).dy,
        closeTo(44, .1),
      );
      expect(t.takeException(), isNull);
    },
  );
}
