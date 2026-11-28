import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/scheduler.dart';

import '../../app/controller.dart';
import '../../app/ui.dart';
import '../../core/card_design.dart';
import '../../core/models.dart';
import '../../core/platform_card_motion.dart';
import 'card_face.dart';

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
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: const CupertinoNavigationBar(
          previousPageTitle: '返回',
          middle: Text('展示'),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final width = math.min(
                      600.0,
                      math.min(
                        box.maxWidth * .97,
                        box.maxHeight * .83 * CardFace.aspectRatio,
                      ),
                    );
                    if (width <= 0) return const SizedBox.shrink();
                    return Center(
                      child: SizedBox(
                        width: width,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: _reducedMotion
                              ? null
                              : (_) {
                                  _drag = _tilt.value;
                                },
                          onPanUpdate: _reducedMotion
                              ? null
                              : (details) {
                                  final value =
                                      (_drag ?? _tilt.value) +
                                      details.delta / (width * .31);
                                  _aim(value);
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
                              child: child,
                            ),
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(18),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0x25000000),
                                    blurRadius: 34,
                                    offset: Offset(0, 19),
                                  ),
                                  BoxShadow(
                                    color: Color(0x21000000),
                                    blurRadius: 4,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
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
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 348),
                child: Semantics(
                  label: '卡面材质',
                  child: ChoiceBar(
                    value: design.finish,
                    options: const {
                      CardFinish.original: '原样',
                      CardFinish.gloss: '亮面',
                      CardFinish.matte: '磨砂',
                      CardFinish.metal: '金属',
                    },
                    onChanged: _saveFinish,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
