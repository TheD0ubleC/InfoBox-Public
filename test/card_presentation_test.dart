import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/models.dart';
import 'package:infobox/features/cards/card_face.dart';
import 'package:infobox/features/cards/card_presentation.dart';
import 'package:infobox/features/cards/card_surface.dart';
import 'package:infobox/main.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await Future.wait([
      CardSurface.program,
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

  void viewport(WidgetTester t) {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets(
    'details open presentation and finishes persist after reopening',
    (t) async {
      viewport(t);
      final disabledShadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = disabledShadows);
      final controller = testController();
      await controller.unlock();
      final number = Iterable.generate(16, (i) => (i % 7).toString()).join();
      final card = VaultEntry.create(EntryKind.card, {
        'name': '展示用卡片',
        'bank': '示例发卡机构',
        'holder': 'DEMO HOLDER',
        'number': number,
        'expiry': '05/32',
        'cvv': List.filled(4, '6').join(),
        'network': 'Visa',
        'cardDesign': const CardDesign(background: 0xff26466b).encode(),
      });
      await controller.commit(Vault(entries: [card], theme: 'dark'));
      final screenshot = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: screenshot,
          child: InfoBoxApp(controller: controller, preview: false),
        ),
      );
      await t.pumpAndSettle();

      final presentation = find.byType(CardPresentation);
      final face = find.descendant(
        of: presentation,
        matching: find.byType(CardFace),
      );
      await t.tap(find.byKey(ValueKey('card_entry_${card.id}')));
      await t.pumpAndSettle();
      Future<void> open() async {
        await t.tap(find.byKey(const ValueKey('open_card_presentation')));
        await t.pumpAndSettle();
        expect(presentation, findsOneWidget);
      }

      Future<void> capture(String name) async {
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final image =
              await (screenshot.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = await Directory('build/review/card-presentation')
              .create(recursive: true);
          await File('${dir.path}/$name.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      await open();
      expect(
        find.descendant(
          of: face,
          matching: find.text(maskedCardNumber(number)),
        ),
        findsOneWidget,
      );
      expect(find.text(number), findsNothing);
      expect(find.text(card.value('cvv')), findsNothing);
      expect(t.widget<CardFace>(face).design!.finish, CardFinish.original);

      for (final (label, finish) in [
        ('亮面', CardFinish.gloss),
        ('磨砂', CardFinish.matte),
        ('金属', CardFinish.metal),
      ]) {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        expect(t.widget<CardFace>(face).design!.finish, finish);
        await capture(finish.name);
      }
      final saved = controller.vault!.active.single;
      expect(saved.ancestors, contains(card.revision));
      expect(saved.value('number'), number);

      t.view.physicalSize = const Size(932, 430);
      await t.pumpAndSettle();
      final landscape = t.getRect(face);
      expect(
        landscape.width / landscape.height,
        closeTo(CardFace.aspectRatio, .01),
      );
      expect(landscape.right, lessThan(t.getTopLeft(find.text('金属')).dx));
      await capture('landscape');
      debugDisableShadows = disabledShadows;

      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(430, 932);
      await t.pumpAndSettle();
      await open();
      expect(t.widget<CardFace>(face).design!.finish, CardFinish.metal);

      // Background auto-lock restores this route. The design comes from encrypted storage.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(controller.unlocked, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      if (!controller.unlocked) {
        await t.tap(find.text('解锁'));
        await t.pumpAndSettle();
      }
      expect(presentation, findsOneWidget);
      expect(t.widget<CardFace>(face).design!.finish, CardFinish.metal);
    },
  );

  testWidgets('sensor motion stays within 12 degrees and pauses offscreen', (
    t,
  ) async {
    viewport(t);
    final controller = testController();
    await controller.unlock();
    final card = VaultEntry.create(EntryKind.card, {'name': '示例卡'});
    await controller.commit(Vault(entries: [card]));
    var starts = 0, stops = 0;
    final samples = StreamController<Offset>.broadcast(
      onListen: () => starts++,
      onCancel: () => stops++,
    );
    addTearDown(samples.close);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await t.pumpWidget(
      CupertinoApp(
        home: ValueListenableBuilder(
          valueListenable: reduced,
          builder: (context, enabled, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: enabled),
            child: child!,
          ),
          child: CardPresentation(
            controller: controller,
            id: card.id,
            motionSource: () => samples.stream,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Matrix4 matrix() => t
        .widget<Transform>(find.byKey(const ValueKey('presentation_tilt')))
        .transform;

    expect(starts, 1);
    samples.add(const Offset(4, 0));
    await t.pumpAndSettle();
    expect(matrix().entry(0, 0), closeTo(math.cos(12 * math.pi / 180), .001));
    expect(matrix().entry(0, 2), greaterThan(0));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(stops, 1);
    expect(matrix().entry(0, 2), 0);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(starts, 2);
    final gesture = await t.startGesture(t.getCenter(find.byType(CardFace)));
    await gesture.moveBy(const Offset(100, 0));
    await gesture.moveBy(const Offset(100, 0));
    await t.pumpAndSettle();
    expect(matrix().entry(0, 2), greaterThan(0));
    await gesture.up();
    await t.pumpAndSettle();
    expect(matrix().entry(0, 2), 0);
    reduced.value = true;
    await t.pumpAndSettle();
    expect(stops, 2);
    samples.add(const Offset(1, 1));
    await t.drag(find.byType(CardFace), const Offset(80, 10));
    await t.pumpAndSettle();
    expect(matrix().entry(0, 2), 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('each finish responds to tilt without drifting at rest', (
    t,
  ) async {
    final tilt = ValueNotifier(Offset.zero);
    addTearDown(tilt.dispose);
    final boundary = GlobalKey();
    Future<Uint8List> sample() async {
      return (await t.runAsync(() async {
        final layer =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await layer.toImage();
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return rgba!.buffer.asUint8List();
      }))!;
    }

    final neutral = <Uint8List>[];
    for (final finish in [
      CardFinish.gloss,
      CardFinish.matte,
      CardFinish.metal,
    ]) {
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(
                width: 160,
                height: 100,
                child: ColoredBox(
                  color: const Color(0xff425d73),
                  child: CardSurface(finish, tilt),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final still = await sample();
      tilt.value = const Offset(.7, -.36);
      await t.pump();
      final moved = await sample();
      final changed = Iterable<int>.generate(16000)
          .where((i) => (still[i * 4] - moved[i * 4]).abs() > 2);
      expect(changed.length, greaterThan(1000), reason: finish.name);
      tilt.value = Offset.zero;
      await t.pump();
      expect(await sample(), orderedEquals(still));
      neutral.add(still);
    }
    for (var i = 0; i < neutral.length; i++) {
      expect(
        neutral[i],
        isNot(orderedEquals(neutral[(i + 1) % neutral.length])),
      );
    }
  });
}
