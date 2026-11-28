import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../app/ui.dart';
import '../../app/motion.dart';
import '../../core/models.dart';
import '../../core/card_design.dart';
import '../../core/contacts/phone_number.dart';
import '../../core/contacts/email_presets.dart';
import '../cards/card_face.dart';
import '../cards/card_presentation.dart';
import 'editor.dart';
import 'fields.dart';
import 'country_flag.dart';
import 'email_logo.dart';

class EntryDetail extends StatefulWidget {
  const EntryDetail({required this.controller, required this.id, super.key});
  final VaultController controller;
  final String id;
  @override
  State<EntryDetail> createState() => _EntryDetailState();
}

class _EntryDetailState extends State<EntryDetail>
    with SessionPageState<EntryDetail>, WidgetsBindingObserver {
  final visible = <String>{};
  Timer? timer, copiedTimer;
  String? copied;
  ScrollController scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || visible.isEmpty) return;
    timer?.cancel();
    setState(visible.clear);
  }

  @override
  Map<String, dynamic> captureSession() => {
    'scroll': scroll.hasClients ? scroll.offset : 0,
  };
  @override
  void restoreSession(Map<String, dynamic> value) {
    scroll.dispose();
    scroll = ScrollController(
      initialScrollOffset: (value['scroll'] as num? ?? 0).toDouble(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    copiedTimer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void reveal(String key) {
    if (!widget.controller.unlocked) return;
    if (visible.contains(key)) {
      setState(() => visible.remove(key));
      return;
    }
    setState(() => visible.add(key));
    timer?.cancel();
    timer = Timer(const Duration(seconds: 20), () {
      if (mounted) setState(visible.clear);
    });
  }

  Future<void> copy(VaultEntry e, FieldSpec f) async {
    if (f.secret && !await widget.controller.verify()) return;
    await widget.controller.security.copy(
      e.kind == EntryKind.phone && f.key == 'number'
          ? PhoneParts.fromEntry(e).national
          : e.value(f.key),
    );
    if (!mounted) return;
    setState(() => copied = f.key);
    copiedTimer?.cancel();
    copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => copied = null);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final all = widget.controller.vault?.active.where(
        (e) => e.id == widget.id,
      );
      if (all == null || all.isEmpty) return const SizedBox();
      final e = all.first, v = widget.controller.vault!;
      final image = v.assets[e.imageId];
      final logo = emailLogoAsset(emailLogoId(e));
      final region = e.kind == EntryKind.phone
          ? PhoneParts.knownRegion(e)
          : null;
      final fields = fieldsFor(e.kind)
          .where((f) => f.key != 'notes' && e.value(f.key).isNotEmpty)
          .toList();
      const retentionKeys = {'lastAction', 'cycle', 'deadline'};
      final linked = v.active
          .where((other) => e.links.contains(other.id))
          .toList();
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: CupertinoNavigationBar(
          previousPageTitle: '返回',
          middle: Text(kindLabel(e.kind)),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () async {
              visible.clear();
              timer?.cancel();
              setState(() {});
              if (e.kind == EntryKind.card &&
                  !await widget.controller.verify()) {
                return;
              }
              if (!context.mounted) return;
              Navigator.push(
                context,
                InfoRoute<void>(
                  location: SessionLocation('editor', {
                    'kind': e.kind.name,
                    'id': e.id,
                  }),
                  builder: (_) => EntryEditor(
                    controller: widget.controller,
                    kind: e.kind,
                    entry: e,
                  ),
                ),
              );
            },
            child: const Text('编辑'),
          ),
        ),
        child: SafeArea(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              if (e.kind == EntryKind.card) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    e.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                CupertinoButton(
                  key: const ValueKey('open_card_presentation'),
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    if (visible.isNotEmpty) setState(visible.clear);
                    timer?.cancel();
                    Navigator.push(
                      context,
                      InfoRoute<void>(
                        location: SessionLocation('card_presentation', {
                          'id': e.id,
                        }),
                        builder: (_) => CardPresentation(
                          controller: widget.controller,
                          id: e.id,
                        ),
                      ),
                    );
                  },
                  child: Semantics(
                    label: '展示卡片',
                    child: CardFace(entry: e, image: image),
                  ),
                ),
                const SizedBox(height: 24),
              ] else ...[
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: surface(context),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: image != null
                            ? CroppedImage(
                                bytes: image,
                                x: e.cropX,
                                y: e.cropY,
                                zoom: e.zoom,
                              )
                            : logo != null
                            ? EmailLogo(logo)
                            : Icon(
                                e.kind == EntryKind.email
                                    ? CupertinoIcons.envelope
                                    : CupertinoIcons.device_phone_portrait,
                                color: accent,
                                size: 29,
                              ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (region != null) ...[
                            CountryFlag(region: region, width: 24),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              e.kind == EntryKind.phone
                                  ? displayPhoneTitle(e)
                                  : e.title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (e.kind != EntryKind.phone) const SizedBox(height: 24),
              ],
              if (e.kind == EntryKind.phone) ...[
                const SectionLabel('保号'),
                Group(
                  children: [
                    ActionRow(
                      '下次截止',
                      value: e.deadline == null ? '未设置' : dateText(e.deadline),
                    ),
                    ActionRow(
                      '已完成保号',
                      color: accent,
                      onTap: widget.controller.busy
                          ? null
                          : () => perform(context, () async {
                              if (await confirm(
                                context,
                                '已完成保号？',
                                e.value('cycle').isEmpty
                                    ? '记录今天，并清除本次截止日期。'
                                    : '记录今天，并重新计算截止日期。',
                              )) {
                                await widget.controller.completePhone(e);
                              }
                            }),
                    ),
                    for (final f in fields)
                      if (f.key == 'lastAction' || f.key == 'cycle')
                        _field(e, f),
                  ],
                ),
                const SizedBox(height: 24),
              ],
              Group(
                children: [
                  for (final f in fields)
                    if (!retentionKeys.contains(f.key) &&
                        (f.key != 'name' || e.kind == EntryKind.card))
                      _field(e, f),
                ],
              ),
              if (e.value('notes').isNotEmpty) ...[
                const SectionLabel('备注'),
                Panel(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        e.value('notes'),
                        style: const TextStyle(fontSize: 15, height: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
              if (linked.isNotEmpty) ...[
                const SectionLabel('关联'),
                Group(
                  children: [
                    for (final other in linked)
                      ActionRow(
                        other.title,
                        onTap: () => Navigator.push(
                          context,
                          InfoRoute<void>(
                            location: SessionLocation('detail', {
                              'id': other.id,
                            }),
                            builder: (_) => EntryDetail(
                              controller: widget.controller,
                              id: other.id,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              Group(
                children: [
                  ActionRow(
                    '删除资料',
                    color: CupertinoColors.systemRed,
                    onTap: widget.controller.busy
                        ? null
                        : () => perform(context, () async {
                            if (await confirm(context, '删除这条资料？', '')) {
                              await widget.controller.saveEntry(
                                e.edit(
                                  deleted: true,
                                  fields: const {},
                                  links: const [],
                                  removeImage: true,
                                ),
                              );
                              if (context.mounted) Navigator.pop(context);
                            }
                          }),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget _field(VaultEntry e, FieldSpec f) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                f.label,
                style: TextStyle(fontSize: 12, color: secondary(context)),
              ),
              const SizedBox(height: 5),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  f.secret && !visible.contains(f.key)
                      ? f.key == 'number'
                            ? maskedCardNumber(e.value(f.key))
                            : '•••• ••••'
                      : e.kind == EntryKind.phone && f.key == 'number'
                      ? displayPhoneNumber(e)
                      : e.value(f.key),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
        if (f.secret)
          IconAction(
            key: ValueKey('reveal_${f.key}'),
            icon: visible.contains(f.key)
                ? CupertinoIcons.eye_slash
                : CupertinoIcons.eye,
            label: '显示或隐藏${f.label}',
            onPressed: () => reveal(f.key),
          ),
        if ([
          'number',
          'cvv',
          'address',
          'recovery',
          'linkedPhone',
        ].contains(f.key))
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => perform(context, () => copy(e, f)),
            child: MotionSwitch(
              child: Icon(
                copied == f.key
                    ? CupertinoIcons.check_mark
                    : CupertinoIcons.doc_on_doc,
                key: ValueKey(copied == f.key),
                size: 19,
                semanticLabel: e.kind == EntryKind.phone && f.key == 'number'
                    ? '复制号码（不含区号）'
                    : '复制${f.label}',
              ),
            ),
          ),
      ],
    ),
  );
}
