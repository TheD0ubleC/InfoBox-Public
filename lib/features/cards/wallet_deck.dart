import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, SliverConstraints;

import '../../app/motion.dart';
import '../../app/ui.dart';
import '../../core/display_preferences.dart';
import '../../core/models.dart';
import 'card_face.dart';

/// Each card owns one full-size face. Cards later in paint order cover the
/// ones behind them, so revealing a card only changes the deck's geometry.
class WalletDeck extends StatelessWidget {
  const WalletDeck({
    required this.cards,
    required this.vault,
    required this.onCardTap,
    this.selectedId,
    this.expanded = false,
    this.onCollapse,
    super.key,
  });

  final List<VaultEntry> cards;
  final Vault vault;
  final String? selectedId;
  final bool expanded;
  final ValueChanged<VaultEntry> onCardTap;
  final ValueChanged<String>? onCollapse;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) => _DeckViewport(
      deck: this,
      constraints: constraints,
      duration: motionTime(context),
    ),
  );
}

typedef _Slot = ({Rect rect, double angle});

_Slot _between(_Slot from, _Slot to, double t) => (
  rect: Rect.lerp(from.rect, to.rect, t)!,
  angle: lerpDouble(from.angle, to.angle, t)!,
);

class _DeckViewport extends StatefulWidget {
  const _DeckViewport({
    required this.deck,
    required this.constraints,
    required this.duration,
  });
  final WalletDeck deck;
  final SliverConstraints constraints;
  final Duration duration;
  @override
  State<_DeckViewport> createState() => _DeckViewportState();
}

class _DeckViewportState extends State<_DeckViewport>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  final _faces = <String, Widget>{};
  late List<_Slot> _from, _to;
  double _oldFooter = 0, _footer = 0;
  BuildContext? _tapped;
  String? _tappedId;

  void _layout() {
    final deck = widget.deck;
    final width = widget.constraints.crossAxisExtent;
    final count = deck.cards.length;
    final style = deck.vault.display.cardStack;
    final selected = deck.cards.indexWhere(
      (card) => card.id == deck.selectedId,
    );
    final peek = switch (style) {
      CardStackStyle.compact => 48.0,
      CardStackStyle.fan || CardStackStyle.offset => 56.0,
      _ => 60.0,
    };
    var y = selected >= 0 || deck.expanded ? 1.0 : 9.0;
    _to = List.generate(count, (i) {
      final open = deck.expanded || i == selected;
      final depth = open ? 0 : math.min(3, count - 1 - i);
      final inset = switch (style) {
        CardStackStyle.compact => depth * 2.5,
        CardStackStyle.fan => depth * 4.0,
        _ => 0.0,
      };
      final shift = style == CardStackStyle.offset ? depth * 4.0 : 0.0;
      final cardWidth = math.max(1.0, width - 2 * inset - shift);
      final rect = Rect.fromLTWH(
        inset,
        y,
        cardWidth,
        cardWidth / CardFace.aspectRatio,
      );
      if (open) {
        y = rect.bottom + (deck.expanded ? 14 : 44);
      } else {
        final nearSelection = selected > i && selected - i <= 2;
        y += nearSelection ? math.max(44.0, peek - 10) : peek;
      }
      return (
        rect: rect,
        angle: style == CardStackStyle.fan ? -.016 * depth : 0.0,
      );
    });
    _footer = selected == count - 1 ? 50 : 16;
  }

  @override
  void initState() {
    super.initState();
    _layout();
    _from = _to;
    _oldFooter = _footer;
    _motion.addStatusListener((status) {
      if (status == AnimationStatus.completed) _revealTapped();
    });
  }

  void _revealTapped() {
    final anchor = _tapped;
    final id = _tappedId;
    _tapped = null;
    _tappedId = null;
    if (anchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !anchor.mounted || widget.deck.selectedId != id) return;
      final position = Scrollable.of(anchor).position;
      final box = anchor.findRenderObject() as RenderBox;
      if (!box.attached || position.isScrollingNotifier.value) return;
      final viewport = RenderAbstractViewport.of(box);
      final top = viewport.getOffsetToReveal(box, 0).offset;
      // Leave the fold control within reach as well as the entire card face.
      final bottom = viewport
          .getOffsetToReveal(
            box,
            1,
            rect: Rect.fromLTWH(0, 0, box.size.width, box.size.height + 44),
          )
          .offset;
      final offset = position.pixels
          .clamp(math.min(bottom, top), top)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((offset - position.pixels).abs() < .5) return;
      if (widget.duration == Duration.zero) {
        position.jumpTo(offset);
      } else {
        position.animateTo(
          offset,
          duration: widget.duration,
          curve: motionCurve,
        );
      }
    });
  }

  @override
  void didUpdateWidget(_DeckViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.deck, deck = widget.deck;
    final dataChanged = !identical(old.vault, deck.vault);
    if (dataChanged) _faces.clear();
    final reset =
        oldWidget.constraints.crossAxisExtent !=
            widget.constraints.crossAxisExtent ||
        old.cards.length != deck.cards.length ||
        (dataChanged &&
            Iterable<int>.generate(deck.cards.length)
                .any((i) => old.cards[i].id != deck.cards[i].id));
    final change =
        reset ||
        old.expanded != deck.expanded ||
        old.selectedId != deck.selectedId ||
        old.vault.display.cardStack != deck.vault.display.cardStack;
    if (!change) {
      if (widget.duration == Duration.zero && _motion.isAnimating) {
        _motion.value = 1;
      }
      return;
    }
    final t = motionCurve.transform(_motion.value);
    _from = t == 1
        ? _to
        : List.generate(_to.length, (i) => _between(_from[i], _to[i], t));
    _oldFooter = lerpDouble(_oldFooter, _footer, t)!;
    _layout();
    if (reset || widget.duration == Duration.zero) {
      _from = _to;
      _oldFooter = _footer;
      _motion.value = 1;
      _revealTapped();
    } else {
      _motion.duration = widget.duration;
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    builder: (context, _) {
      final deck = widget.deck;
      final constraints = widget.constraints;
      final progress = motionCurve.transform(_motion.value);
      _Slot slot(int i) =>
          progress == 1 ? _to[i] : _between(_from[i], _to[i], progress);
      final start = constraints.scrollOffset + constraints.cacheOrigin;
      final end = start + constraints.remainingCacheExtent;
      // Card tops remain ordered throughout the interpolation. Only mount
      // faces intersecting the viewport/cache, including partially covered ones.
      var first = 0, hi = _to.length;
      final overhang = constraints.crossAxisExtent / CardFace.aspectRatio + 24;
      while (first < hi) {
        final mid = (first + hi) ~/ 2;
        if (slot(mid).rect.top < start - overhang) {
          first = mid + 1;
        } else {
          hi = mid;
        }
      }
      final children = <Widget>[];
      final visible = <String>{};
      for (var i = first; i < _to.length; i++) {
        final placement = slot(i);
        if (placement.rect.top > end + 24) break;
        final card = deck.cards[i];
        visible.add(card.id);
        final face = _faces.putIfAbsent(
          card.id,
          () => RepaintBoundary(
            child: CardFace(
              entry: card,
              image: deck.vault.assets[card.imageId],
            ),
          ),
        );
        final selected = deck.selectedId == card.id;
        children.add(
          Positioned.fromRect(
            key: ValueKey(card.id),
            rect: placement.rect,
            child: Transform.rotate(
              angle: placement.angle,
              alignment: Alignment.topCenter,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x30000000),
                      blurRadius: 5,
                      offset: Offset(0, -1),
                    ),
                  ],
                ),
                child: Builder(
                  builder: (anchor) => Semantics(
                    selected: selected,
                    child: CupertinoButton(
                      key: ValueKey('card_entry_${card.id}'),
                      padding: EdgeInsets.zero,
                      pressedOpacity: 1,
                      onPressed: () {
                        if (deck.onCollapse != null && !selected) {
                          _tapped = anchor;
                          _tappedId = card.id;
                        }
                        deck.onCardTap(card);
                      },
                      child: face,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (selected && deck.onCollapse != null) {
          children.add(
            Positioned(
              left: 0,
              right: 0,
              top: placement.rect.bottom,
              height: 44,
              child: Center(
                child: IconAction(
                  icon: CupertinoIcons.chevron_up,
                  label: '收起卡片',
                  onPressed: () => deck.onCollapse!(card.id),
                ),
              ),
            ),
          );
        }
      }
      _faces.removeWhere((id, _) => !visible.contains(id));
      return SliverToBoxAdapter(
        child: SizedBox(
          height:
              slot(_to.length - 1).rect.bottom +
              lerpDouble(_oldFooter, _footer, progress)!,
          child: Stack(clipBehavior: Clip.none, children: children),
        ),
      );
    },
  );
}
