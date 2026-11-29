import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../core/card_design.dart';

class CardSurface extends StatefulWidget {
  const CardSurface(this.finish, this.tilt, {super.key});
  final CardFinish finish;
  final ValueListenable<Offset>? tilt;
  static ui.FragmentProgram? _loaded;
  static final program = ui.FragmentProgram.fromAsset(
    'assets/shaders/card_finish.frag',
  ).then((program) => _loaded = program);

  @override
  State<CardSurface> createState() => _CardSurfaceState();
}

class _CardSurfaceState extends State<CardSurface> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    final ready = CardSurface._loaded;
    if (ready != null) {
      _shader = ready.fragmentShader();
      return;
    }
    CardSurface.program.then(
      (program) {
        if (mounted) setState(() => _shader = program.fragmentShader());
      },
      onError: (Object _) {
        // The canvas finish also works on renderers without runtime shaders.
      },
    );
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _FinishPainter(widget.finish, widget.tilt, _shader));
}

class _FinishPainter extends CustomPainter {
  _FinishPainter(this.finish, this.tilt, this.shader) : super(repaint: tilt);
  final CardFinish finish;
  final ValueListenable<Offset>? tilt;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    if (finish == CardFinish.original || size.isEmpty) return;
    final angle = tilt?.value ?? Offset.zero;
    final bounds = Offset.zero & size;
    final paint = Paint();
    final effect = shader;
    if (effect != null) {
      effect
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, angle.dx)
        ..setFloat(3, angle.dy)
        ..setFloat(4, finish.index.toDouble());
      paint.shader = effect;
    } else {
      final center = .45 - angle.dx * .18 - angle.dy * .15;
      paint.shader = ui.Gradient.linear(
        Offset(size.width * .12, 0),
        Offset(size.width * .85, size.height),
        [
          const Color(0x13000000),
          switch (finish) {
            CardFinish.gloss => const Color(0x39ffffff),
            CardFinish.metal => const Color(0x52ffffff),
            _ => const Color(0x20ffffff),
          },
          const Color(0x17000000),
        ],
        [0, center, 1],
      );
    }
    canvas.drawRect(bounds, paint);
    final rim = ui.Gradient.linear(
      Offset(
        size.width * (.15 - angle.dx * .4),
        size.height * (-.2 - angle.dy * .3),
      ),
      Offset(size.width * .75, size.height),
      const [
        Color(0x77ffffff),
        Color(0x0effffff),
        Color(0x26000000),
        Color(0x42ffffff),
      ],
      const [0, .37, .74, 1],
    );
    paint
      ..shader = rim
      ..style = PaintingStyle.stroke
      ..strokeWidth = .85;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        bounds.deflate(.43),
        const Radius.circular(17.57),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_FinishPainter oldDelegate) =>
      finish != oldDelegate.finish ||
      tilt != oldDelegate.tilt ||
      shader != oldDelegate.shader;
}
