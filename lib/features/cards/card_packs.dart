import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../app/ui.dart';
import '../../core/display_preferences.dart';
import '../../core/models.dart';
import 'gallery.dart';

class CardPacksPage extends StatelessWidget {
  const CardPacksPage({required this.controller, super.key});
  final VaultController controller;

  void _edit(BuildContext context, [CardPack? pack]) => Navigator.push(
    context,
    InfoRoute<void>(
      location: SessionLocation('card_pack_editor', {'id': pack?.id}),
      builder: (_) => CardPackEditor(controller: controller, pack: pack),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final vault = controller.vault;
      if (vault == null) return const SizedBox();
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: CupertinoNavigationBar(
          previousPageTitle: '设置',
          middle: const Text('收纳包'),
          trailing: IconAction(
            key: const ValueKey('add_card_pack'),
            icon: CupertinoIcons.plus,
            label: '新建收纳包',
            onPressed: controller.busy ? null : () => _edit(context),
          ),
        ),
        child: SafeArea(
          child: vault.cardPacks.isEmpty
              ? const EmptyContent(title: '暂无收纳包')
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  children: [
                    Group(
                      children: [
                        for (final pack in vault.cardPacks)
                          ActionRow(
                            pack.name,
                            key: ValueKey('card_pack_${pack.id}'),
                            value: '${pack.cards.length} 张',
                            onTap: () => _edit(context, pack),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      );
    },
  );
}

class CardPackEditor extends StatefulWidget {
  const CardPackEditor({required this.controller, this.pack, super.key});
  final VaultController controller;
  final CardPack? pack;

  @override
  State<CardPackEditor> createState() => _CardPackEditorState();
}

class _CardPackEditorState extends State<CardPackEditor>
    with SessionPageState<CardPackEditor> {
  late final name = TextEditingController(text: widget.pack?.name);
  late final selected = <String>{...?widget.pack?.cards};
  bool saving = false;
  String? error;

  @override
  Map<String, dynamic> captureSession() => {
    'name': name.text,
    'cards': selected.toList(),
  };

  @override
  void restoreSession(Map<String, dynamic> value) {
    name.text = value['name'] as String? ?? '';
    selected
      ..clear()
      ..addAll(List<String>.from(value['cards'] as List? ?? []));
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = widget.controller, vault = widget.controller.vault;
    if (saving || vault == null) return;
    final title = name.text.trim();
    if (title.isEmpty ||
        vault.cardPacks.any(
          (pack) =>
              pack.id != widget.pack?.id &&
              pack.name.toLowerCase() == title.toLowerCase(),
        )) {
      setState(() => error = title.isEmpty ? '请输入名称' : '已有同名收纳包');
      return;
    }
    final created = widget.pack == null;
    final next = CardPack(
      id: widget.pack?.id ?? uuid.v4(),
      name: title,
      cards: selected,
    );
    setState(() {
      saving = true;
      error = null;
    });
    await perform(context, () async {
      await c.commit(
        vault.copy(
          cardPacks: [
            for (final pack in vault.cardPacks)
              if (pack.id == next.id)
                next
              else
                pack.withCards(
                  pack.cards.where((id) => !selected.contains(id)),
                ),
            if (created) next,
          ],
        ),
        updateReminders: false,
      );
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  Future<void> _delete() async {
    if (!await confirm(context, '删除收纳包？', '其中的银行卡会回到未分组。') || !mounted) {
      return;
    }
    final c = widget.controller, vault = widget.controller.vault;
    if (vault == null) return;
    await perform(context, () async {
      await c.commit(
        vault.copy(
          cardPacks: vault.cardPacks
              .where((pack) => pack.id != widget.pack?.id)
              .toList(),
        ),
        updateReminders: false,
      );
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.controller.vault;
    if (vault == null) return const SizedBox();
    final cards = vault.orderedEntries(kind: EntryKind.card);
    final previousPacks = {
      for (final pack in vault.cardPacks)
        if (pack.id != widget.pack?.id)
          for (final card in pack.cards) card: pack.name,
    };
    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: CupertinoNavigationBar(
        previousPageTitle: '收纳包',
        middle: Text(widget.pack == null ? '新建收纳包' : '编辑收纳包'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: saving ? null : _save,
          child: saving ? const CupertinoActivityIndicator() : const Text('保存'),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            Panel(
              child: CupertinoTextField(
                key: const ValueKey('card_pack_name'),
                controller: name,
                placeholder: '名称',
                inputFormatters: [LengthLimitingTextInputFormatter(40)],
                padding: const EdgeInsets.all(16),
                decoration: null,
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  error!,
                  style: const TextStyle(
                    color: CupertinoColors.systemRed,
                    fontSize: 13,
                  ),
                ),
              ),
            const SectionLabel('银行卡'),
            if (cards.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: EmptyContent(title: '暂无银行卡'),
              )
            else
              Group(
                children: [
                  for (final card in cards)
                    ActionRow(
                      card.title,
                      subtitle: [
                        cardNetworkTitle(card),
                        ?previousPacks[card.id],
                      ].join(' · '),
                      trailing: CupertinoSwitch(
                        key: ValueKey('pack_card_${card.id}'),
                        value: selected.contains(card.id),
                        onChanged: saving
                            ? null
                            : (value) => setState(() {
                                if (value) {
                                  selected.add(card.id);
                                } else {
                                  selected.remove(card.id);
                                }
                              }),
                      ),
                    ),
                ],
              ),
            if (widget.pack != null) ...[
              const SizedBox(height: 24),
              Group(
                children: [
                  ActionRow(
                    '删除收纳包',
                    color: CupertinoColors.systemRed,
                    onTap: saving ? null : _delete,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
