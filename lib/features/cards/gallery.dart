import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/motion.dart';
import '../../app/route.dart';
import '../../app/ui.dart';
import '../../core/card_design.dart';
import '../../core/card_network.dart';
import '../../core/display_preferences.dart';
import '../../core/models.dart';
import '../entries/detail.dart';
import 'card_face.dart';

String cardNetworkTitle(VaultEntry card) {
  final name = _fieldTitle(card, 'network');
  return cardNetwork(name)?.label ?? (name.isEmpty ? '未设置卡组织' : name);
}

String _fieldTitle(VaultEntry card, String field) =>
    card.value(field).trim().replaceAll(RegExp(r'\s+'), ' ');

String _groupTitle(CardGrouping grouping, VaultEntry card) {
  if (grouping == CardGrouping.network) return cardNetworkTitle(card);
  final issuer = grouping == CardGrouping.issuer;
  final value = _fieldTitle(card, issuer ? 'bank' : 'cardType');
  return value.isNotEmpty
      ? value
      : issuer
      ? '未设置发卡机构'
      : '未设置卡类型';
}

String? _cardHeading(CardGrouping grouping, VaultEntry card) {
  final bank = card.value('bank').trim();
  return bank.isEmpty || grouping == CardGrouping.issuer ? null : bank;
}

class _CardSection {
  const _CardSection(this.id, this.title, this.cards);
  final String id;
  final String? title;
  final List<VaultEntry> cards;
}

List<_CardSection> _sections(Vault vault, List<VaultEntry> cards) {
  if (cards.isEmpty) return [];
  final grouping = vault.display.cardGrouping;
  switch (grouping) {
    case CardGrouping.none:
      return [_CardSection('all', null, cards)];
    case CardGrouping.issuer:
    case CardGrouping.network:
    case CardGrouping.cardType:
      final groups = <String, List<VaultEntry>>{};
      for (final card in cards) {
        final title = _groupTitle(grouping, card);
        final specified = switch (grouping) {
          CardGrouping.issuer => card.value('bank').trim().isNotEmpty,
          CardGrouping.network => card.value('network').trim().isNotEmpty,
          _ => card.value('cardType').trim().isNotEmpty,
        };
        groups
            .putIfAbsent(specified ? title.toLowerCase() : '', () => [])
            .add(card);
      }
      return [
        for (final group in groups.entries)
          _CardSection(
            '${grouping.name}:${group.key}',
            _groupTitle(grouping, group.value.first),
            group.value,
          ),
      ];
    case CardGrouping.packs:
      final packByCard = {
        for (final pack in vault.cardPacks)
          for (final id in pack.cards) id: pack.id,
      };
      final groups = <String?, List<VaultEntry>>{};
      for (final card in cards) {
        groups.putIfAbsent(packByCard[card.id], () => []).add(card);
      }
      return [
        for (final pack in vault.cardPacks)
          if (groups[pack.id] case final members?)
            _CardSection('pack:${pack.id}', pack.name, members),
        if (groups[null] case final members?)
          _CardSection('ungrouped', '未分组', members),
      ];
  }
}

void _openCard(
  BuildContext context,
  VaultController controller,
  VaultEntry card,
) {
  Navigator.push(
    context,
    InfoRoute<void>(
      location: SessionLocation('detail', {'id': card.id}),
      builder: (_) => EntryDetail(controller: controller, id: card.id),
    ),
  );
}

List<Widget> cardGallerySlivers(
  BuildContext context,
  VaultController controller,
  List<VaultEntry> cards, {
  required bool searching,
  required String? expandedGroup,
  required ValueChanged<String> toggleGroup,
}) {
  if (cards.isEmpty) return [];
  final vault = controller.vault!;
  final layout = vault.display.cardStack;
  if (!searching &&
      cards.length > 1 &&
      layout != CardStackStyle.none &&
      vault.display.stackScope == CardStackScope.all) {
    return [
      SliverList.builder(
        key: const ValueKey('all_cards_stack'),
        itemCount: cards.length,
        itemBuilder: (context, index) {
          final card = cards[index];
          if (index == cards.length - 1) {
            return _GalleryCard(
              card: card,
              vault: vault,
              title: null,
              onTap: () => _openCard(context, controller, card),
            );
          }
          return _CardStackTab(
            card: card,
            vault: vault,
            depth: math.min(cards.length - 1 - index, 3),
            onTap: () => _openCard(context, controller, card),
          );
        },
      ),
    ];
  }
  final slivers = <Widget>[];
  for (final section in _sections(vault, cards)) {
    final stacked =
        !searching && layout != CardStackStyle.none && section.cards.length > 1;
    if (stacked) {
      if (vault.display.stackOpening == CardStackOpening.inline) {
        slivers.add(
          _InlineCardStack(
            key: ValueKey('inline_stack_${section.id}'),
            controller: controller,
            vault: vault,
            section: section,
            open: section.id == expandedGroup,
            onToggle: () => toggleGroup(section.id),
          ),
        );
        continue;
      }
      final name = section.title ?? '银行卡';
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: CupertinoButton(
              key: ValueKey('card_stack_${section.id}'),
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.push(
                context,
                InfoRoute<void>(
                  location: SessionLocation('card_group', {'id': section.id}),
                  builder: (_) => CardGroupPage(
                    controller: controller,
                    groupId: section.id,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GalleryHeading(name, count: section.cards.length),
                  _CardStack(cards: section.cards, vault: vault, style: layout),
                ],
              ),
            ),
          ),
        ),
      );
      continue;
    }
    if (section.title case final title?) {
      slivers.add(SliverToBoxAdapter(child: _GalleryHeading(title)));
    }
    slivers.add(
      SliverList.builder(
        itemCount: section.cards.length,
        itemBuilder: (context, i) {
          final card = section.cards[i];
          return _GalleryCard(
            card: card,
            vault: vault,
            title: _cardHeading(vault.display.cardGrouping, card),
            onTap: () => _openCard(context, controller, card),
          );
        },
      ),
    );
  }
  return slivers;
}

class _CardStackTab extends StatelessWidget {
  const _CardStackTab({
    required this.card,
    required this.vault,
    required this.depth,
    required this.onTap,
  });

  final VaultEntry card;
  final Vault vault;
  final int depth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = vault.display.cardStack;
    final inset = style == CardStackStyle.compact ? 3.0 * depth : 0.0;
    final offset = style == CardStackStyle.offset ? 6.0 * depth : 0.0;
    final angle = style == CardStackStyle.fan ? -.012 * depth : 0.0;
    final design = CardDesign.decode(card.value('cardDesign'));
    final bank = _fieldTitle(card, 'bank');
    final digits = card.value('number').replaceAll(RegExp(r'\D'), '');
    final lastFour =
        design.element(CardField.number).visible && digits.length >= 4
        ? digits.substring(digits.length - 4)
        : null;
    final name = bank.isEmpty || lastFour == null ? card.title : bank;
    return Padding(
      padding: EdgeInsets.only(left: inset, right: inset + offset),
      child: CupertinoButton(
        key: ValueKey('card_entry_${card.id}'),
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: Transform(
          alignment: Alignment.bottomCenter,
          transform: Matrix4.rotationZ(angle),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: SizedBox(
              height: style == CardStackStyle.compact ? 44 : 54,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: CardFace(
                        entry: card,
                        image: vault.assets[card.imageId],
                        design: design.copy(elements: const []),
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x99000000), Color(0x63000000)],
                      ),
                      border: Border(top: BorderSide(color: Color(0x55ffffff))),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xffffffff),
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (lastFour != null)
                          Text(
                            '•• $lastFour',
                            style: const TextStyle(
                              color: Color(0xffefeff2),
                              fontFamily: 'InfoBox Mono',
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryHeading extends StatelessWidget {
  const _GalleryHeading(this.title, {this.count, this.expanded});
  final String title;
  final int? count;
  final bool? expanded;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink(context),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (count != null) ...[
          Text(
            '$count 张',
            style: TextStyle(color: secondary(context), fontSize: 13),
          ),
          const SizedBox(width: 6),
          if (expanded case final open?)
            AnimatedRotation(
              turns: open ? .5 : 0,
              duration: motionTime(context),
              curve: motionCurve,
              child: Icon(
                CupertinoIcons.chevron_down,
                size: 15,
                color: secondary(context),
              ),
            )
          else
            const CupertinoListTileChevron(),
        ],
      ],
    ),
  );
}

class _GalleryCard extends StatelessWidget {
  const _GalleryCard({
    required this.card,
    required this.vault,
    required this.title,
    required this.onTap,
  });
  final VaultEntry card;
  final Vault vault;
  final String? title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: CupertinoButton(
      key: ValueKey('card_entry_${card.id}'),
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final label?) _GalleryHeading(label),
          CardFace(entry: card, image: vault.assets[card.imageId]),
        ],
      ),
    ),
  );
}

class _InlineCardStack extends StatefulWidget {
  const _InlineCardStack({
    required this.controller,
    required this.vault,
    required this.section,
    required this.open,
    required this.onToggle,
    super.key,
  });
  final VaultController controller;
  final Vault vault;
  final _CardSection section;
  final bool open;
  final VoidCallback onToggle;

  @override
  State<_InlineCardStack> createState() => _InlineCardStackState();
}

class _InlineCardStackState extends State<_InlineCardStack>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
  );
  late final _progress = _animation.drive(CurveTween(curve: motionCurve));
  // Keep a nonzero extent even at the first frame so the sliver stays lazy.
  late final _extent = _progress.drive(Tween<double>(begin: .08, end: 1));

  @override
  void didUpdateWidget(covariant _InlineCardStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    final duration = motionTime(context);
    if (duration == Duration.zero) {
      _animation.value = widget.open ? 1 : 0;
      return;
    }
    _animation.duration = duration;
    if (widget.open) {
      _animation.forward();
    } else {
      _animation.reverse().then((_) {
        if (mounted && !widget.open) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.section.cards;
    final vault = widget.vault;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.open ? 4 : 20),
            child: CupertinoButton(
              key: ValueKey('card_stack_${widget.section.id}'),
              padding: EdgeInsets.zero,
              onPressed: widget.onToggle,
              child: Semantics(
                expanded: widget.open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _GalleryHeading(
                      widget.section.title ?? '银行卡',
                      count: cards.length,
                      expanded: widget.open,
                    ),
                    MotionExpand(
                      open: !widget.open,
                      child: _CardStack(
                        cards: cards,
                        vault: vault,
                        style: vault.display.cardStack,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (widget.open || !_animation.isDismissed)
          SliverList.builder(
            itemCount: cards.length,
            itemBuilder: (context, index) {
              final card = cards[index];
              return SizeTransition(
                sizeFactor: _extent,
                child: FadeTransition(
                  opacity: _progress,
                  child: IgnorePointer(
                    ignoring: !widget.open,
                    child: ExcludeSemantics(
                      excluding: !widget.open,
                      child: _GalleryCard(
                        card: card,
                        vault: vault,
                        title: _cardHeading(vault.display.cardGrouping, card),
                        onTap: () =>
                            _openCard(context, widget.controller, card),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _CardStack extends StatelessWidget {
  const _CardStack({
    required this.cards,
    required this.vault,
    required this.style,
  });
  final List<VaultEntry> cards;
  final Vault vault;
  final CardStackStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = math.min(cards.length, 3);
      final step = switch (style) {
        CardStackStyle.wallet => 29.0,
        CardStackStyle.compact => 12.0,
        CardStackStyle.offset => 20.0,
        CardStackStyle.fan => 18.0,
        CardStackStyle.none => 0.0,
      };
      final fan = style == CardStackStyle.fan;
      final offset = style == CardStackStyle.offset;
      final margin = fan ? 18.0 : 0.0;
      final drift = offset ? 11.0 : 0.0;
      final frontWidth = box.maxWidth - 2 * margin - drift * (count - 1);
      final height = frontWidth / (85.6 / 53.98);
      return ExcludeSemantics(
        child: SizedBox(
          height: height + (count - 1) * step + margin,
          child: Stack(
            children: [
              for (var layer = 0; layer < count; layer++)
                Positioned(
                  top: margin / 2 + layer * step,
                  left:
                      margin +
                      layer * drift +
                      (style == CardStackStyle.compact
                          ? 5.0 * (count - 1 - layer)
                          : 0),
                  width:
                      frontWidth -
                      (style == CardStackStyle.compact
                          ? 10.0 * (count - 1 - layer)
                          : 0),
                  child: Transform.rotate(
                    alignment: Alignment.bottomCenter,
                    angle: fan ? (layer - count + 1) * .055 : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x30000000),
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: CardFace(
                        entry: cards[count - 1 - layer],
                        image: vault.assets[cards[count - 1 - layer].imageId],
                      ),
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

class CardGroupPage extends StatelessWidget {
  const CardGroupPage({
    required this.controller,
    required this.groupId,
    super.key,
  });
  final VaultController controller;
  final String groupId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final vault = controller.vault;
      if (vault == null) return const SizedBox();
      final sections = _sections(
        vault,
        vault.orderedEntries(kind: EntryKind.card),
      );
      final section = sections.where((s) => s.id == groupId).firstOrNull;
      final cards = section?.cards ?? const <VaultEntry>[];
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: CupertinoNavigationBar(
          previousPageTitle: '返回',
          middle: Text(section?.title ?? '银行卡'),
        ),
        child: SafeArea(
          child: cards.isEmpty
              ? const EmptyContent(title: '暂无银行卡')
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  itemCount: cards.length,
                  itemBuilder: (context, index) => _GalleryCard(
                    card: cards[index],
                    vault: vault,
                    title: _cardHeading(
                      vault.display.cardGrouping,
                      cards[index],
                    ),
                    onTap: () => _openCard(context, controller, cards[index]),
                  ),
                ),
        ),
      );
    },
  );
}
