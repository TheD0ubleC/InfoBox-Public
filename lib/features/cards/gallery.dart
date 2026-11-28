import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/ui.dart';
import '../../core/card_network.dart';
import '../../core/display_preferences.dart';
import '../../core/models.dart';
import '../entries/detail.dart';
import 'card_face.dart';

String cardNetworkTitle(VaultEntry card) {
  final network = card.value('network').trim();
  return cardNetwork(network)?.label ?? (network.isEmpty ? '未设置卡组织' : network);
}

class _CardSection {
  const _CardSection(this.id, this.title, this.cards);
  final String id;
  final String? title;
  final List<VaultEntry> cards;
}

List<_CardSection> _sections(Vault vault, List<VaultEntry> cards) {
  if (cards.isEmpty) return [];
  switch (vault.display.cardGrouping) {
    case CardGrouping.none:
      return [_CardSection('all', null, cards)];
    case CardGrouping.network:
      final groups = <String, List<VaultEntry>>{};
      for (final card in cards) {
        final title = cardNetworkTitle(card);
        groups.putIfAbsent(title.toLowerCase(), () => []).add(card);
      }
      return [
        for (final group in groups.entries)
          _CardSection(
            'network:${group.key}',
            cardNetworkTitle(group.value.first),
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
}) {
  if (cards.isEmpty) return [];
  final vault = controller.vault!;
  final networkGroups = vault.display.cardGrouping == CardGrouping.network;
  final layout = vault.display.cardStack;
  final slivers = <Widget>[];
  for (final section in _sections(vault, cards)) {
    final stacked =
        !searching && layout != CardStackStyle.none && section.cards.length > 1;
    if (stacked) {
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
            showNetwork: !networkGroups,
            onTap: () => _openCard(context, controller, card),
          );
        },
      ),
    );
  }
  return slivers;
}

class _GalleryHeading extends StatelessWidget {
  const _GalleryHeading(this.title, {this.count});
  final String title;
  final int? count;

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
    required this.showNetwork,
    required this.onTap,
  });
  final VaultEntry card;
  final Vault vault;
  final bool showNetwork;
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
          if (showNetwork) _GalleryHeading(cardNetworkTitle(card)),
          CardFace(entry: card, image: vault.assets[card.imageId]),
        ],
      ),
    ),
  );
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
                    showNetwork:
                        vault.display.cardGrouping != CardGrouping.network,
                    onTap: () => _openCard(context, controller, cards[index]),
                  ),
                ),
        ),
      );
    },
  );
}
