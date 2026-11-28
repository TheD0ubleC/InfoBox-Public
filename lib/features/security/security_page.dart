import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/ui.dart';
import '../../app/route.dart';
import '../../core/security/access_settings.dart';

class SecurityPage extends StatelessWidget {
  const SecurityPage({required this.controller, super.key});
  final VaultController controller;
  Future<void> chooseLockDelay(BuildContext context) async {
    final value = await showInfoActions<int>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          for (final item in AccessSettings.lockDelays.entries)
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
    if (value != null && context.mounted) {
      await perform(context, () => controller.setLockDelay(value));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: const CupertinoNavigationBar(
        previousPageTitle: '设置',
        middle: Text('解锁'),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            const SectionLabel('系统验证'),
            Group(
              children: [
                ActionRow(
                  '后台锁定',
                  key: const ValueKey('lock_delay_picker'),
                  value: AccessSettings.lockDelays[controller.lockAfterSeconds],
                  onTap: controller.busy
                      ? null
                      : () => chooseLockDelay(context),
                ),
                if (controller.authInfo.biometric)
                  ActionRow(controller.authInfo.label, value: '可用'),
                ActionRow(
                  controller.security.isSimulation ? '设备验证' : 'iPhone 密码',
                  value: controller.authInfo.available ? '已启用' : '不可用',
                ),
                ActionRow(
                  '自动解锁',
                  trailing: CupertinoSwitch(
                    key: const ValueKey('automatic_unlock'),
                    value:
                        controller.automaticUnlock &&
                        controller.authInfo.available,
                    onChanged: controller.busy || !controller.authInfo.available
                        ? null
                        : (v) => perform(
                            context,
                            () => controller.setAutomaticUnlock(v),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
