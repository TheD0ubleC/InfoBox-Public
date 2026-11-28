import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../core/card_design.dart';

class CardSurface extends CustomPainter {
  CardSurface(this.finish, this.tilt) : super(repaint: tilt);

  final CardFinish finish;
  final ValueListenable<Offset>? tilt;
  Size? _grainSize;
  late Float32List _grainLight, _grainDark;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final angle = tilt?.value ?? Offset.zero;
    final paint = Paint();
    switch (finish) {
      case CardFinish.original:
        return;
      case CardFinish.gloss:
        final center = (.30 - angle.dx * .24 - angle.dy * .14).clamp(.09, .76);
        paint.shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width * .78, size.height),
          const [
            Color(0x00ffffff),
            Color(0x07ffffff),
            Color(0x45ffffff),
            Color(0x0affffff),
            Color(0x00000000),
            Color(0x32000000),
          ],
          [0, center - .08, center + .07, center + .10, center + .13, 1],
        );
        canvas.drawRect(bounds, paint);
      case CardFinish.matte:
        paint.shader = ui.Gradient.radial(
          Offset(
            size.width * (.34 - angle.dx * .15),
            size.height * (.12 - angle.dy * .13),
          ),
          size.width * .86,
          const [Color(0x29ffffff), Color(0x07ffffff), Color(0x21000000)],
          const [0, .56, 1],
        );
        canvas.drawRect(bounds, paint);
        if (_grainSize != size) {
          _grainSize = size;
          _grainLight = _grain(size, 14);
          _grainDark = _grain(size, 39);
        }
        canvas.drawRawPoints(ui.PointMode.points, _grainLight, _light);
        canvas.drawRawPoints(ui.PointMode.points, _grainDark, _dark);
      case CardFinish.metal:
        final center = .43 - angle.dx * .20 - angle.dy * .12;
        paint.shader = ui.Gradient.linear(
          Offset(size.width * .18, 0),
          Offset(size.width * .78, size.height),
          const [
            Color(0x2f000000),
            Color(0x00ffffff),
            Color(0x57ffffff),
            Color(0x11ffffff),
            Color(0x38000000),
            Color(0x1fffffff),
          ],
          [0, center - .09, center, center + .14, center + .26, 1],
        );
        canvas.drawRect(bounds, paint);
        paint
          ..shader = null
          ..strokeWidth = .55;
        final grain = math.Random(41);
        for (var y = .7; y < size.height; y += 1.2 + grain.nextDouble() * 1.8) {
          final start = grain.nextDouble() * size.width * .3;
          final end = size.width - grain.nextDouble() * size.width * .3;
          paint.color = grain.nextBool()
              ? const Color(0x1cffffff)
              : const Color(0x1a000000);
          canvas.drawLine(Offset(start, y), Offset(end, y), paint);
        }
    }
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = switch (finish) {
        CardFinish.gloss => const Color(0x47ffffff),
        CardFinish.matte => const Color(0x20ffffff),
        _ => const Color(0x50ffffff),
      };
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds.deflate(.5), const Radius.circular(17.5)),
      paint,
    );
  }

  // Generate a stable grain once per size, with no allocation on sensor frames.
  static Float32List _grain(Size size, int seed) {
    final random = math.Random(seed);
    final count = math.min(22000, (size.width * size.height / 20).round());
    final points = Float32List(2 * count);
    for (var i = 0; i < points.length; i += 2) {
      points[i] = random.nextDouble() * size.width;
      points[i + 1] = random.nextDouble() * size.height;
    }
    return points;
  }

  static final _light = Paint()
    ..color = const Color(0x29ffffff)
    ..strokeWidth = .7;
  static final _dark = Paint()
    ..color = const Color(0x20000000)
    ..strokeWidth = .65;

  @override
  bool shouldRepaint(CardSurface oldDelegate) =>
      finish != oldDelegate.finish || tilt != oldDelegate.tilt;
}
