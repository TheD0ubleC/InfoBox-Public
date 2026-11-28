import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../core/models.dart';
import '../../core/card_design.dart';
import '../../core/card_network.dart';
import 'card_surface.dart';
import 'network_logo.dart';

class CroppedImage extends StatelessWidget {
  const CroppedImage({
    required this.bytes,
    this.x = 0,
    this.y = 0,
    this.zoom = 1,
    super.key,
  });
  final Uint8List bytes;
  final double x, y, zoom;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: Transform.scale(
      scale: zoom,
      alignment: Alignment(x, y),
      child: SizedBox.expand(
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          alignment: Alignment(x, y),
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) =>
              const Center(child: Icon(CupertinoIcons.photo)),
        ),
      ),
    ),
  );
}

class CardFace extends StatelessWidget {
  const CardFace({
    required this.entry,
    this.image,
    this.design,
    this.selected,
    this.onSelect,
    this.onMove,
    this.tilt,
    super.key,
  });
  final VaultEntry entry;
  final Uint8List? image;
  final CardDesign? design;
  final CardField? selected;
  final ValueChanged<CardField>? onSelect;
  final void Function(CardField, double, double)? onMove;
  final ValueListenable<Offset>? tilt;
  static const aspectRatio = 85.6 / 53.98;
  @override
  Widget build(BuildContext context) {
    final d = design ?? CardDesign.decode(entry.value('cardDesign'));
    final color = Color(d.resolvedTextColor);
    final shadow = color.computeLuminance() > .35
        ? const Color(0x66000000)
        : const Color(0x66ffffff);
    return Semantics(
      label: entry.title,
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: LayoutBuilder(
            builder: (c, box) {
              final scale = box.maxWidth / 360, inset = 16 * scale;
              final width = box.maxWidth - inset * 2,
                  height = box.maxHeight - inset * 2;
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: Color(d.background)),
                  if (image != null)
                    CroppedImage(
                      bytes: image!,
                      x: entry.cropX,
                      y: entry.cropY,
                      zoom: entry.zoom,
                    ),
                  if (d.finish != CardFinish.original)
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: CardSurface(d.finish, tilt),
                        ),
                      ),
                    ),
                  for (final e in d.elements.where((e) => e.visible))
                    Builder(
                      builder: (context) {
                        final network = e.field == CardField.network
                            ? cardNetwork(entry.value('network'))
                            : null;
                        final w = width * e.width,
                            h =
                                ((network == null
                                        ? e.fontSize * 1.6
                                        : d.logoSize) +
                                    8) *
                                scale;
                        final freeX = (width - w).clamp(0.0, double.infinity),
                            freeY = (height - h).clamp(0.0, double.infinity);
                        final raw = entry.value(e.field.name);
                        final text = e.field == CardField.number
                            ? maskedCardNumber(raw)
                            : raw.isEmpty && onSelect != null
                            ? cardFieldLabel(e.field)
                            : raw;
                        return Positioned(
                          left: inset + freeX * e.x,
                          top: inset + freeY * e.y,
                          width: w,
                          height: h,
                          child: GestureDetector(
                            key: ValueKey('card_field_${e.field.name}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: onSelect == null
                                ? null
                                : () => onSelect!(e.field),
                            onPanStart: onSelect == null
                                ? null
                                : (_) => onSelect!(e.field),
                            onPanUpdate: onMove == null
                                ? null
                                : (details) => onMove!(
                                    e.field,
                                    freeX == 0 ? 0 : details.delta.dx / freeX,
                                    freeY == 0 ? 0 : details.delta.dy / freeY,
                                  ),
                            child: Container(
                              padding: EdgeInsets.all(3 * scale),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: selected == e.field
                                      ? const Color(0xff007aff)
                                      : const Color(0x00000000),
                                  width: 1,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: network != null
                                      ? NetworkLogo(
                                          network: network,
                                          style: d.logoStyle,
                                          height: d.logoSize * scale,
                                        )
                                      : Text(
                                          text,
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: color,
                                            fontFamily:
                                                (e.font ?? d.font).family,
                                            fontFamilyFallback: const [
                                              'InfoBox Sans',
                                            ],
                                            fontSize: e.fontSize * scale,
                                            fontWeight:
                                                FontWeight.values[d.weightFor(
                                                          e,
                                                        ) ~/
                                                        100 -
                                                    1],
                                            fontVariations: [
                                              FontVariation(
                                                'wght',
                                                d.weightFor(e).toDouble(),
                                              ),
                                            ],
                                            fontStyle: d.italicFor(e)
                                                ? FontStyle.italic
                                                : FontStyle.normal,
                                            shadows: image == null
                                                ? null
                                                : [
                                                    Shadow(
                                                      color: shadow,
                                                      blurRadius: 4,
                                                    ),
                                                  ],
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
