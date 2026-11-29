import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/motion.dart';
import '../../app/route.dart';
import '../../app/ui.dart';
import '../../core/card_network.dart';
import '../../core/display_preferences.dart';
import '../../core/models.dart';
import '../entries/detail.dart';
import 'card_face.dart';
import 'wallet_deck.dart';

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
      WalletDeck(
        key: const ValueKey('all_cards_stack'),
        cards: cards,
        vault: vault,
        selectedId: expandedGroup,
        onCardTap: (card) => expandedGroup == card.id
            ? _openCard(context, controller, card)
            : toggleGroup(card.id),
        onCollapse: toggleGroup,
      ),
    ];
  }
  final slivers = <Widget>[];
  for (final section in _sections(vault, cards)) {
    final stacked =
        !searching && layout != CardStackStyle.none && section.cards.length > 1;
    if (stacked) {
      final inline = vault.display.stackOpening == CardStackOpening.inline;
      final open = inline && section.id == expandedGroup;
      void activate() {
        if (inline) {
          toggleGroup(section.id);
        } else {
          Navigator.push(
            context,
            InfoRoute<void>(
              location: SessionLocation('card_group', {'id': section.id}),
              builder: (_) =>
                  CardGroupPage(controller: controller, groupId: section.id),
            ),
          );
        }
      }

      slivers.add(
        SliverMainAxisGroup(
          key: ValueKey('stack_section_${section.id}'),
          slivers: [
            SliverToBoxAdapter(
              child: CupertinoButton(
                key: ValueKey('card_stack_${section.id}'),
                padding: EdgeInsets.zero,
                onPressed: activate,
                child: Semantics(
                  expanded: inline ? open : null,
                  child: _GalleryHeading(
                    section.title ?? '银行卡',
                    count: section.cards.length,
                    expanded: inline ? open : null,
                  ),
                ),
              ),
            ),
            WalletDeck(
              cards: section.cards,
              vault: vault,
              expanded: open,
              onCardTap: (card) =>
                  open ? _openCard(context, controller, card) : activate(),
            ),
          ],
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
