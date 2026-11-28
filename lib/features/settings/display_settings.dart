import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/ui.dart';
import '../../core/display_preferences.dart';
import '../cards/card_packs.dart';

class DisplaySettings extends StatelessWidget {
  const DisplaySettings({
    required this.controller,
    required this.enabled,
    super.key,
  });
  final VaultController controller;
  final bool enabled;

  static const pages = {
    HomeCategory.all: '全部',
    HomeCategory.card: '银行卡',
    HomeCategory.email: '邮箱',
    HomeCategory.phone: '手机号',
  };
  static const groups = {
    CardGrouping.issuer: '按发卡机构',
    CardGrouping.network: '按卡组织',
    CardGrouping.cardType: '按卡类型',
    CardGrouping.packs: '手动收纳包',
    CardGrouping.none: '不分组',
  };
  static const stacks = {
    CardStackStyle.none: '不堆叠',
    CardStackStyle.wallet: '钱包',
    CardStackStyle.compact: '紧凑',
    CardStackStyle.offset: '阶梯',
    CardStackStyle.fan: '扇形',
  };
  static const stackOpenings = {
    CardStackOpening.page: '进入新页面',
    CardStackOpening.inline: '原地展开',
  };
  static const stackScopes = {
    CardStackScope.all: '全部堆叠',
    CardStackScope.grouped: '按分组堆叠',
  };

  Future<void> _choose<T>(
    BuildContext context,
    Map<T, String> choices,
    DisplayPreferences Function(DisplayPreferences, T) update,
  ) async {
    final choice = await showInfoActions<T>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          for (final item in choices.entries)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, item.key),
              child: Text(
                item.value,
                style: const TextStyle(fontFamily: 'InfoBox Sans'),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消', style: TextStyle(fontFamily: 'InfoBox Sans')),
        ),
      ),
    );
    final vault = controller.vault;
    if (choice == null || vault == null || !context.mounted) return;
    await perform(
      context,
      () => controller.commit(
        vault.copy(display: update(vault.display, choice)),
        updateReminders: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final display = controller.vault!.display;
    return Group(
      children: [
        ActionRow(
          '默认页面',
          key: const ValueKey('default_page_setting'),
          value: pages[display.startPage],
          onTap: enabled
              ? () => _choose(
                  context,
                  pages,
                  (d, page) => d.copy(startPage: page),
                )
              : null,
        ),
        ActionRow(
          '银行卡分组',
          key: const ValueKey('card_grouping_setting'),
          value: groups[display.cardGrouping],
          onTap: enabled
              ? () => _choose(
                  context,
                  groups,
                  (d, grouping) => d.copy(cardGrouping: grouping),
                )
              : null,
        ),
        ActionRow(
          '卡片堆叠',
          key: const ValueKey('card_stack_setting'),
          value: stacks[display.cardStack],
          onTap: enabled
              ? () => _choose(
                  context,
                  stacks,
                  (d, stack) => d.copy(cardStack: stack),
                )
              : null,
        ),
        ActionRow(
          '堆叠范围',
          key: const ValueKey('card_stack_scope_setting'),
          value: stackScopes[display.stackScope],
          onTap: enabled
              ? () => _choose(
                  context,
                  stackScopes,
                  (d, scope) => d.copy(stackScope: scope),
                )
              : null,
        ),
        if (display.stackScope == CardStackScope.grouped)
          ActionRow(
            '卡堆打开方式',
            key: const ValueKey('card_stack_opening_setting'),
            value: stackOpenings[display.stackOpening],
            onTap: enabled
                ? () => _choose(
                    context,
                    stackOpenings,
                    (d, opening) => d.copy(stackOpening: opening),
                  )
                : null,
          ),
        ActionRow(
          '管理收纳包',
          key: const ValueKey('manage_card_packs'),
          onTap: enabled
              ? () => Navigator.push(
                  context,
                  InfoRoute<void>(
                    location: const SessionLocation('card_packs'),
                    builder: (_) => CardPacksPage(controller: controller),
                  ),
                )
              : null,
        ),
      ],
    );
  }
}
