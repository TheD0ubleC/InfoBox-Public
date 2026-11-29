import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/scheduler.dart';

import '../../app/controller.dart';
import '../../app/motion.dart';
import '../../app/ui.dart';
import '../../core/card_design.dart';
import '../../core/models.dart';
import '../../core/platform_card_motion.dart';
import 'card_face.dart';
import 'card_surface.dart';

class CardPresentation extends StatefulWidget {
  const CardPresentation({
    required this.controller,
    required this.id,
    this.motionSource = cardMotion,
    super.key,
  });

  final VaultController controller;
  final String id;
  final Stream<Offset> Function() motionSource;

  @override
  State<CardPresentation> createState() => _CardPresentationState();
}

class _CardPresentationState extends State<CardPresentation>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _maxTilt = 12 * math.pi / 180;
  final _tilt = ValueNotifier(Offset.zero);
  late final Ticker _ticker = createTicker(_follow);
  StreamSubscription<Offset>? _motion;
  Duration _lastFrame = Duration.zero;
  Offset _target = Offset.zero, _sensor = Offset.zero;
  Offset? _drag;
  bool _onScreen = false, _reducedMotion = false;
  late bool _foreground =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = ModalRoute.isCurrentOf(context) ?? true;
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _updateMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateMotion();
  }

  void _updateMotion() {
    if (_onScreen && _foreground && !_reducedMotion) {
      _motion ??= widget.motionSource().listen(
        (value) {
          _sensor = value;
          if (_drag == null) _aim(value);
        },
        onError: (Object _) {
          _sensor = Offset.zero;
          if (_drag == null) _aim(Offset.zero);
        },
      );
    } else {
      unawaited(_motion?.cancel());
      _motion = null;
      _drag = null;
      _target = _sensor = Offset.zero;
      _ticker.stop();
      _tilt.value = Offset.zero;
    }
  }

  void _aim(Offset value) {
    if (_reducedMotion || !_foreground || !_onScreen) return;
    _target = value.distanceSquared > 1 ? value / value.distance : value;
    if (!_ticker.isActive && _tilt.value != _target) {
      _lastFrame = Duration.zero;
      _ticker.start();
    }
  }

  void _follow(Duration elapsed) {
    final difference = _target - _tilt.value;
    if (difference.distanceSquared < .000025) {
      _tilt.value = _target;
      _ticker.stop();
      return;
    }
    // One continuous filter handles sensor updates without restarting a tween.
    final deltaMs = (elapsed - _lastFrame).inMicroseconds / 1000;
    _lastFrame = elapsed;
    _tilt.value += difference * (1 - math.exp(-deltaMs / 56));
  }

  void _endDrag() {
    _drag = null;
    _aim(_sensor);
  }

  Future<void> _saveFinish(CardFinish finish) async {
    final controller = widget.controller;
    final entry = controller.vault?.active
        .where((e) => e.id == widget.id && e.kind == EntryKind.card)
        .firstOrNull;
    if (controller.busy || entry == null) return;
    final design = CardDesign.decode(entry.value('cardDesign'));
    if (finish == design.finish) return;
    await perform(
      context,
      () => controller.saveEntry(
        entry.edit(
          fields: {
            ...entry.fields,
            'cardDesign': design.copy(finish: finish).encode(),
          },
        ),
        updateReminders: false,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_motion?.cancel());
    _ticker.dispose();
    _tilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final vault = widget.controller.vault;
      final entry = vault?.active
          .where((e) => e.id == widget.id && e.kind == EntryKind.card)
          .firstOrNull;
      if (vault == null || entry == null) return const SizedBox.shrink();
      final design = CardDesign.decode(entry.value('cardDesign'));
      final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
      final base = dark ? const Color(0xff101115) : const Color(0xffe7e8eb);
      final light = Color.lerp(
        dark ? const Color(0xff303239) : const Color(0xfffafafa),
        Color(design.background),
        dark ? .12 : .035,
      )!;
      final card = _stage(entry, vault, design, dark);
      return CupertinoPageScaffold(
        backgroundColor: base,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-.32, -.26),
              radius: 1.05,
              colors: [light, base],
            ),
          ),
          child: SafeArea(
            minimum: const EdgeInsets.all(8),
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth > box.maxHeight * 1.25;
                return Stack(
                  children: [
                    Positioned.fill(
                      left: wide ? 50 : 10,
                      right: wide ? 84 : 10,
                      top: wide ? 8 : 44,
                      bottom: wide ? 8 : 86,
                      child: card,
                    ),
                    Align(
                      alignment: wide
                          ? Alignment.centerRight
                          : Alignment.bottomCenter,
                      child: Padding(
                        padding: wide
                            ? const EdgeInsets.only(right: 4)
                            : const EdgeInsets.only(bottom: 12),
                        child: _FinishPicker(
                          value: design.finish,
                          vertical: wide,
                          onChanged: _saveFinish,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.topLeft,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size.square(44),
                        onPressed: () => Navigator.maybePop(context),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ink(context).withValues(alpha: .07),
                          ),
                          child: SizedBox.square(
                            dimension: 32,
                            child: Icon(
                              CupertinoIcons.xmark,
                              size: 15,
                              color: ink(context),
                              semanticLabel: '关闭展示',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _stage(
    VaultEntry entry,
    Vault vault,
    CardDesign design,
    bool dark,
  ) => LayoutBuilder(
    builder: (context, box) {
      final width = math.min(
        720.0,
        math.min(
          box.maxWidth * .975,
          box.maxHeight * .90 * CardFace.aspectRatio,
        ),
      );
      if (width <= 0) return const SizedBox.shrink();
      return Center(
        child: SizedBox(
          width: width,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: _reducedMotion ? null : (_) => _drag = _tilt.value,
            onPanUpdate: _reducedMotion
                ? null
                : (details) {
                    _aim(
                      (_drag ?? _tilt.value) + details.delta / (width * .31),
                    );
                    _drag = _target;
                  },
            onPanEnd: _reducedMotion ? null : (_) => _endDrag(),
            onPanCancel: _reducedMotion ? null : _endDrag,
            child: ValueListenableBuilder(
              valueListenable: _tilt,
              builder: (context, angle, child) => Transform(
                key: const ValueKey('presentation_tilt'),
                alignment: Alignment.center,
                transformHitTests: false,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .6 / width)
                  ..rotateY(angle.dx * _maxTilt)
                  ..rotateX(-angle.dy * _maxTilt),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xff000000)
                            .withValues(alpha: dark ? .56 : .22),
                        blurRadius: 25,
                        spreadRadius: -7,
                        offset: Offset(3 - angle.dx * 11, 16 - angle.dy * 9),
                      ),
                      BoxShadow(
                        color: Color.lerp(
                          Color(design.background),
                          const Color(0xff24252a),
                          .5,
                        )!,
                        blurRadius: .8,
                        offset: Offset(-angle.dx * 1.8, 1.4 - angle.dy * 1.8),
                      ),
                    ],
                  ),
                  child: child,
                ),
              ),
              child: RepaintBoundary(
                child: CardFace(
                  entry: entry,
                  image: vault.assets[entry.imageId],
                  design: design,
                  tilt: _tilt,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _FinishPicker extends StatelessWidget {
  const _FinishPicker({
    required this.value,
    required this.vertical,
    required this.onChanged,
  });
  final CardFinish value;
  final bool vertical;
  final ValueChanged<CardFinish> onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = [
      for (final (finish, label) in const [
        (CardFinish.original, '原样'),
        (CardFinish.gloss, '亮面'),
        (CardFinish.matte, '磨砂'),
        (CardFinish.metal, '金属'),
      ])
        Semantics(
          selected: value == finish,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => onChanged(finish),
            child: SizedBox(
              width: 62,
              height: 58,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: motionTime(context),
                    curve: motionCurve,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: 1.5,
                        color: value == finish
                            ? ink(context)
                            : const Color(0x00000000),
                      ),
                    ),
                    child: ClipOval(
                      child: SizedBox.square(
                        dimension: 22,
                        child: ColoredBox(
                          color: switch (finish) {
                            CardFinish.original => const Color(0xff545861),
                            CardFinish.gloss => const Color(0xff373d46),
                            CardFinish.matte => const Color(0xff74777c),
                            CardFinish.metal => const Color(0xff91979e),
                          },
                          child: finish == CardFinish.original
                              ? null
                              : CardSurface(finish, null),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: value == finish
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: value == finish
                          ? ink(context)
                          : secondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
    return Flex(
      direction: vertical ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      children: choices,
    );
  }
}
