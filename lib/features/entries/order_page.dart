import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../app/controller.dart';
import '../../app/motion.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../app/ui.dart';
import '../../core/contacts/phone_number.dart';
import '../../core/models.dart';
import 'fields.dart';

class EntryOrderPage extends StatefulWidget {
  const EntryOrderPage({
    required this.controller,
    required this.kind,
    super.key,
  });
  final VaultController controller;
  final EntryKind kind;

  @override
  State<EntryOrderPage> createState() => _EntryOrderPageState();
}

class _EntryOrderPageState extends State<EntryOrderPage>
    with SessionPageState<EntryOrderPage> {
  Vault get _vault => widget.controller.vault!;
  late bool _manual = _vault.entryOrder.containsKey(widget.kind);
  late List<String> _ids = _currentOrder();
  bool _saving = false;

  List<String> _currentOrder({bool useManual = true}) => _vault
      .orderedEntries(kind: widget.kind, useManual: useManual)
      .map((e) => e.id)
      .toList();

  @override
  Map<String, dynamic> captureSession() => {
    'ids': [..._ids],
    'manual': _manual,
  };

  @override
  void restoreSession(Map<String, dynamic> value) {
    final current = _currentOrder();
    final ids = List<String>.from(value['ids'] as List? ?? []);
    if (ids.length == current.length &&
        setEquals(ids.toSet(), current.toSet())) {
      _ids = ids;
      _manual = value['manual'] == true;
    }
  }

  void _move(int from, int to) {
    if (_saving || from == to) return;
    setState(() {
      _ids.insert(to, _ids.removeAt(from));
      _manual = true;
    });
  }

  Future<void> _moveMenu(VaultEntry entry) async {
    final from = _ids.indexOf(entry.id);
    final to = await showInfoActions<int>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: Text(_title(entry)),
        actions: [
          if (from > 0)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, from - 1),
              child: const Text('上移'),
            ),
          if (from < _ids.length - 1)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, from + 1),
              child: const Text('下移'),
            ),
          if (from > 1)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, 0),
              child: const Text('移到顶部'),
            ),
          if (from < _ids.length - 2)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, _ids.length - 1),
              child: const Text('移到底部'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消'),
        ),
      ),
    );
    if (to != null && mounted) _move(from, to);
  }

  Future<void> _save() async {
    if (_saving || !widget.controller.unlocked) return;
    final changed =
        _manual != _vault.entryOrder.containsKey(widget.kind) ||
        !listEquals(_ids, _currentOrder());
    if (!changed) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    await perform(context, () async {
      await widget.controller.setEntryOrder(widget.kind, _manual ? _ids : null);
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => _saving = false);
  }

  String _title(VaultEntry e) =>
      e.kind == EntryKind.phone ? displayPhoneTitle(e) : e.title;

  String _subtitle(VaultEntry e) => switch (e.kind) {
    EntryKind.card => e.value('bank'),
    EntryKind.email => e.value('address'),
    EntryKind.phone => displayPhoneNumber(e),
  };

  @override
  Widget build(BuildContext context) {
    final vault = widget.controller.vault;
    if (vault == null) return const SizedBox();
    final entries = {for (final e in vault.active) e.id: e};
    final items = [for (final id in _ids) ?entries[id]];
    return PopScope(
      canPop: !_saving,
      child: CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: CupertinoNavigationBar(
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          middle: Text('${kindLabel(widget.kind)}排序'),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _saving ? null : _save,
            child: _saving
                ? const CupertinoActivityIndicator()
                : const Text('完成'),
          ),
        ),
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                sliver: SliverReorderableList(
                  itemCount: items.length,
                  onReorderItem: _move,
                  proxyDecorator: (child, _, animation) =>
                      MediaQuery.disableAnimationsOf(context)
                      ? child
                      : ScaleTransition(
                          scale: animation
                              .drive(CurveTween(curve: motionCurve))
                              .drive(Tween(begin: 1.0, end: 1.02)),
                          child: child,
                        ),
                  itemBuilder: (context, index) {
                    final e = items[index];
                    final title = _title(e), subtitle = _subtitle(e);
                    return Padding(
                      key: ValueKey('order_row_${e.id}'),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Panel(
                        child: CupertinoListTile(
                          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                          title: Text(
                            title,
                            style: const TextStyle(fontSize: 16),
                          ),
                          subtitle: subtitle.isEmpty || title == subtitle
                              ? null
                              : Text(
                                  subtitle,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: secondary(context),
                                  ),
                                ),
                          trailing: ReorderableDragStartListener(
                            index: index,
                            enabled: !_saving,
                            child: CupertinoButton(
                              key: ValueKey('order_handle_${e.id}'),
                              padding: EdgeInsets.zero,
                              minimumSize: const Size.square(44),
                              onPressed: !_saving && items.length > 1
                                  ? () => _moveMenu(e)
                                  : null,
                              child: Icon(
                                CupertinoIcons.line_horizontal_3,
                                color: secondary(context),
                                size: 20,
                                semanticLabel: '调整$title的顺序',
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (_manual)
                SliverToBoxAdapter(
                  child: Center(
                    child: CupertinoButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _manual = false;
                              _ids = _currentOrder(useManual: false);
                            }),
                      child: const Text('恢复默认顺序'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
