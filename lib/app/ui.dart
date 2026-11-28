import 'package:flutter/cupertino.dart';

import 'motion.dart';
import 'route.dart';

const accent = Color(0xff007aff);
const pageInset = EdgeInsets.symmetric(horizontal: 20);
Color background(BuildContext c) => CupertinoDynamicColor.resolve(
  const CupertinoDynamicColor.withBrightness(
    color: Color(0xfff2f2f7),
    darkColor: Color(0xff000000),
  ),
  c,
);
Color surface(BuildContext c) => CupertinoDynamicColor.resolve(
  const CupertinoDynamicColor.withBrightness(
    color: Color(0xffffffff),
    darkColor: Color(0xff1c1c1e),
  ),
  c,
);
Color secondary(BuildContext c) =>
    CupertinoDynamicColor.resolve(CupertinoColors.secondaryLabel, c);
Color ink(BuildContext c) =>
    CupertinoDynamicColor.resolve(CupertinoColors.label, c);
Color separator(BuildContext c) => CupertinoDynamicColor.resolve(
  CupertinoColors.separator,
  c,
).withValues(alpha: .22);

Future<void> message(BuildContext c, String text) => showInfoDialog<void>(
  context: c,
  builder: (c) => CupertinoAlertDialog(
    content: Text(text),
    actions: [
      CupertinoDialogAction(
        onPressed: () => Navigator.pop(c),
        child: const Text('好'),
      ),
    ],
  ),
);
Future<bool> confirm(BuildContext c, String title, String text) async =>
    await showInfoDialog<bool>(
      context: c,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: text.isEmpty ? null : Text(text),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(c, true),
            child: const Text('确认'),
          ),
        ],
      ),
    ) ??
    false;
Future<void> perform(BuildContext c, Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {
    if (c.mounted) await message(c, '操作失败，请重试。');
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Text(text, style: TextStyle(fontSize: 13, color: secondary(c))),
  );
}

class Panel extends StatelessWidget {
  const Panel({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext c) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: ColoredBox(color: surface(c), child: child),
  );
}

class Group extends StatelessWidget {
  const Group({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext c) => Panel(
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Container(height: .5, color: separator(c)),
            ),
          children[i],
        ],
      ],
    ),
  );
}

class ActionRow extends StatelessWidget {
  const ActionRow(
    this.title, {
    this.value,
    this.onTap,
    this.trailing,
    this.color,
    this.subtitle,
    this.dense = false,
    super.key,
  });
  final String title;
  final String? value, subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  final bool dense;
  @override
  Widget build(BuildContext c) => CupertinoListTile(
    padding: EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 6 : 12),
    title: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 16, color: color ?? ink(c)),
    ),
    subtitle: subtitle == null
        ? null
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: Text(
              subtitle!,
              maxLines: 2,
              style: TextStyle(fontSize: 12, color: secondary(c)),
            ),
          ),
    additionalInfo: value == null
        ? null
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: Text(
              value!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: secondary(c)),
            ),
          ),
    trailing:
        trailing ?? (onTap == null ? null : const CupertinoListTileChevron()),
    onTap: onTap,
  );
}

class IconAction extends StatelessWidget {
  const IconAction({
    required this.icon,
    required this.label,
    this.onPressed,
    super.key,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext c) => CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    onPressed: onPressed,
    child: Icon(icon, size: 23, semanticLabel: label),
  );
}

class EmptyContent extends StatelessWidget {
  const EmptyContent({required this.title, super.key});
  final String title;
  @override
  Widget build(BuildContext c) => Center(
    child: Text(title, style: TextStyle(color: secondary(c), fontSize: 16)),
  );
}

class ChoiceBar<T> extends StatelessWidget {
  const ChoiceBar({
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final keys = options.keys.toList();
      final i = keys.indexOf(value).clamp(0, keys.length - 1);
      return Container(
        height: 38,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: CupertinoDynamicColor.resolve(
            CupertinoColors.tertiarySystemFill,
            c,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: Alignment(
                keys.length == 1 ? 0 : -1 + i * 2 / (keys.length - 1),
                0,
              ),
              duration: motionTime(c),
              curve: motionCurve,
              child: Container(
                width: (box.maxWidth - 6) / keys.length,
                decoration: BoxDecoration(
                  color: CupertinoDynamicColor.resolve(
                    const CupertinoDynamicColor.withBrightness(
                      color: Color(0xffffffff),
                      darkColor: Color(0xff636366),
                    ),
                    c,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0d000000),
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                for (final key in keys)
                  Expanded(
                    child: Semantics(
                      selected: key == value,
                      button: true,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        onPressed: () => onChanged(key),
                        child: Text(
                          options[key]!,
                          style: TextStyle(
                            fontSize: 13,
                            color: ink(c),
                            fontWeight: key == value
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
