import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/app/motion.dart';
import 'package:infobox/app/route.dart';
import 'package:infobox/app/ui.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/entries/detail.dart';
import 'package:infobox/features/entries/editor.dart';
import 'package:infobox/features/settings/settings.dart';
import 'package:infobox/main.dart';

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
  testWidgets(
    'built-in controls review every page in both themes and capture rendered screens',
    (tester) async {
      var now = DateTime(2026, 11, 26, 23, 59, 58);
      tester.view.physicalSize = const Size(482, 984);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = testController();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: InfoBoxApp(controller: c, now: () => now),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        expect(tester.takeException(), isNull, reason: name);
        // Runtime state and rendered frames, without OS automation or real user data.
        expect(find.textContaining('模拟'), findsNothing);
        expect(find.textContaining('开发'), findsNothing);
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/review/v2').create(recursive: true);
          await File('build/review/v2/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      NavigatorState nav() =>
          tester.state<NavigatorState>(find.byType(Navigator).first);
      Future<void> push(Widget page) async {
        nav().push(InfoRoute<void>(builder: (_) => page));
        await tester.pumpAndSettle();
      }

      Future<void> pop() async {
        nav().pop();
        await tester.pumpAndSettle();
      }

      await capture('01-lock');
      await tester.tap(find.text('解锁'));
      await tester.pumpAndSettle();
      await capture('02-empty');
      final phone = VaultEntry.create(EntryKind.phone, {
        'name': '旅行号码',
        'number': '+81100000',
        'country': '日本',
        'carrier': '运营商品牌',
        'underlyingNetwork': '底层网络',
        'sim': 'eSIM',
        'deadlineMode': 'auto',
        'lastAction': dateText(addCalendarDays(now, -84)),
        'cycle': '90',
      });
      final email = VaultEntry.create(EntryKind.email, {
        'name': '个人邮箱',
        'address': 'personal@example.invalid',
        'provider': '邮箱服务商',
      }).edit(links: [phone.id], imageId: uuid.v4());
      final card = VaultEntry.create(EntryKind.card, {
        'name': '旅行备用卡',
        'bank': '发卡机构',
        'network': 'Visa',
        'number': List.generate(16, (i) => '${i % 10}').join(),
        'cvv': List.filled(3, '0').join(),
        'holder': 'CARDHOLDER',
        'expiry': '12/30',
        'country': '日本',
        'cardType': '信用卡',
      });
      await c.saveEntry(phone);
      await c.saveEntry(
        email,
        image: img.encodePng(img.Image(width: 32, height: 32, numChannels: 4)),
      );
      await c.saveEntry(card);
      for (final (name, days) in [
        ('长期备用', 91),
        ('今日保号', 0),
        ('已过期号码', -2),
        ('无截止日期', null),
      ]) {
        await c.saveEntry(
          VaultEntry.create(EntryKind.phone, {
            'name': name,
            'number': '+0000000',
            'countryCode': 'JP',
            if (days != null) 'deadline': dateText(addCalendarDays(now, days)),
          }),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('剩 91 天'), findsOneWidget);
      await capture('03-home');
      for (final label in ['银行卡', '邮箱', '手机号']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await capture('category-$label');
      }
      expect(find.text('逾期 2 天'), findsOneWidget);
      expect(find.text('今天到期'), findsOneWidget);
      expect(find.text('剩 6 天'), findsOneWidget);
      expect(find.text('剩 91 天'), findsOneWidget);
      double rowY(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(rowY('已过期号码'), lessThan(rowY('今日保号')));
      expect(rowY('今日保号'), lessThan(rowY('旅行号码')));
      expect(rowY('旅行号码'), lessThan(rowY('长期备用')));
      expect(rowY('长期备用'), lessThan(rowY('无截止日期')));
      final search = find.byType(CupertinoSearchTextField);
      await tester.enterText(search, ' +81 (100) 000 ');
      await tester.pumpAndSettle();
      expect(find.text('旅行号码'), findsOneWidget);
      expect(find.text('长期备用'), findsNothing);
      await tester.enterText(search, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      now = addCalendarDays(now, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('剩 90 天'), findsOneWidget);
      expect(find.text('逾期 1 天'), findsOneWidget);
      expect(find.text('今天到期'), findsNothing);
      for (final e in [card, email, phone]) {
        await push(EntryDetail(controller: c, id: e.id));
        if (e.kind == EntryKind.phone) {
          expect(rowY('已完成保号'), lessThan(rowY('手机号码')));
        }
        await capture('detail-${e.kind.name}');
        await pop();
      }
      for (final kind in EntryKind.values) {
        await push(EntryEditor(controller: c, kind: kind));
        await capture('editor-${kind.name}');
        await pop();
      }
      await push(SettingsPage(controller: c));
      expect(find.text('含 1 张图片'), findsOneWidget);
      await capture('settings');
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(c.vault!.theme, 'dark');
      await capture('settings-dark');
      await pop();
      await capture('phones-dark');
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await capture('home-dark');
      await c.commit(c.vault!.copy(theme: 'light'));
      await tester.pumpAndSettle();
      final local = email.edit(fields: {...email.fields, 'name': '工作邮箱'});
      final remote = email.edit(fields: {...email.fields, 'name': '备用邮箱'});
      await c.saveEntry(local);
      await push(
        ImportPreview(
          controller: c,
          incoming: Vault(
            entries: [phone, remote, card],
            assets: c.vault!.assets,
          ),
        ),
      );
      expect(find.text('图片 1'), findsOneWidget);
      await tester.tap(find.text('替换'));
      await tester.pumpAndSettle();
      expect(find.text('资料 3'), findsOneWidget);
      expect(find.text('图片 1'), findsOneWidget);
      expect(find.text('冲突'), findsNothing);
      await tester.tap(find.text('合并'));
      await tester.pumpAndSettle();
      await capture('import');
      await tester.tap(find.text('备用邮箱'));
      await tester.pumpAndSettle();
      await capture('conflict');
      await pop();
      await tester.tap(find.text('使用导入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      expect(c.vault!.active.firstWhere((e) => e.id == email.id).title, '备用邮箱');
      tester.view.physicalSize = const Size(350, 780);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: InfoBoxApp(controller: c, now: () => now, preview: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('手机号'));
      await tester.pumpAndSettle();
      expect(find.text('剩 90 天'), findsOneWidget);
      expect(find.text('+81 100000'), findsOneWidget);
      await capture('phones-narrow');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'S curve transitions respond mid-flight and respect reduced motion',
    (tester) async {
      var selected = 0;
      await tester.pumpWidget(
        CupertinoApp(
          home: StatefulBuilder(
            builder: (c, update) => Center(
              child: SizedBox(
                width: 300,
                child: ChoiceBar<int>(
                  value: selected,
                  options: const {0: '全部', 1: '银行卡', 2: '邮箱'},
                  onChanged: (v) => update(() => selected = v),
                ),
              ),
            ),
          ),
        ),
      );
      final indicator = find
          .descendant(
            of: find.byType(AnimatedAlign),
            matching: find.byType(Container),
          )
          .last;
      final start = tester.getCenter(indicator).dx;
      await tester.tap(find.text('邮箱'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final during = tester.getCenter(
        find
            .descendant(
              of: find.byType(AnimatedAlign),
              matching: find.byType(Container),
            )
            .last,
      );
      await tester.tap(find.text('银行卡'));
      await tester.pumpAndSettle();
      expect(selected, 1);
      expect(during.dx, greaterThan(start));
      expect(during.dx, lessThan(start + 196));
      expect(tester.getCenter(indicator).dx, closeTo(start + 98, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        CupertinoApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MotionExpand(
              open: true,
              child: Builder(
                builder: (c) {
                  expect(motionTime(c), Duration.zero);
                  return const Text('内容');
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
