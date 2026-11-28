import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../app/motion.dart';
import '../../app/ui.dart';
import '../../core/models.dart';
import '../../core/contacts/phone_number.dart';
import '../../core/contacts/email_presets.dart';
import '../cards/card_face.dart';
import '../cards/gallery.dart';
import '../settings/settings.dart';
import 'detail.dart';
import 'editor.dart';
import 'fields.dart';
import 'country_flag.dart';
import 'email_logo.dart';
import 'order_page.dart';

final _phoneQuery = RegExp(r'^[+\d\s()-]+$');

class VaultHome extends StatefulWidget {
  const VaultHome({required this.controller, this.now, super.key});
  final VaultController controller;
  final DateTime Function()? now;
  @override
  State<VaultHome> createState() => _VaultHomeState();
}

class _VaultHomeState extends State<VaultHome>
    with SessionPageState<VaultHome>, WidgetsBindingObserver {
  String? copiedId;
  Timer? copiedTimer;
  late int tab = widget.controller.vault!.display.startPage.index;
  String query = '';
  String? expandedCardGroup;
  final search = TextEditingController();
  ScrollController scroll = ScrollController();
  Timer? _midnight;
  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _scheduleMidnight();
    }
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = _now;
    final nextDay = now.isUtc
        ? DateTime.utc(now.year, now.month, now.day + 1)
        : addCalendarDays(now, 1);
    _midnight = Timer(nextDay.difference(now), () {
      setState(() {});
      _scheduleMidnight();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _scheduleMidnight();
    } else {
      _midnight?.cancel();
    }
  }

  @override
  Map<String, dynamic> captureSession() => {
    'tab': tab,
    'query': query,
    if (expandedCardGroup != null) 'expandedCardGroup': expandedCardGroup,
    'scroll': scroll.hasClients ? scroll.positions.last.pixels : 0,
  };
  @override
  void restoreSession(Map<String, dynamic> value) {
    tab =
        (value['tab'] as int? ??
                widget.controller.vault!.display.startPage.index)
            .clamp(0, 3);
    query = value['query'] as String? ?? '';
    expandedCardGroup = value['expandedCardGroup'] as String?;
    search.text = query;
    scroll.dispose();
    scroll = ScrollController(
      initialScrollOffset: (value['scroll'] as num? ?? 0).toDouble(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    copiedTimer?.cancel();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> copyEntry(VaultEntry e) async {
    await perform(context, () async {
      await widget.controller.security.copy(
        e.kind == EntryKind.phone
            ? PhoneParts.fromEntry(e).national
            : e.value('address'),
      );
      if (!mounted) return;
      setState(() => copiedId = e.id);
      copiedTimer?.cancel();
      copiedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => copiedId = null);
      });
    });
  }

  void open(VaultEntry e) => Navigator.push(
    context,
    InfoRoute<void>(
      location: SessionLocation('detail', {'id': e.id}),
      builder: (_) => EntryDetail(controller: widget.controller, id: e.id),
    ),
  );
  Future<void> add() async {
    final kind = tab > 0
        ? EntryKind.values[tab - 1]
        : await showInfoActions<EntryKind>(
            context: context,
            builder: (c) => CupertinoActionSheet(
              actions: [
                for (final k in EntryKind.values)
                  CupertinoActionSheetAction(
                    onPressed: () => Navigator.pop(c, k),
                    child: Text(kindLabel(k)),
                  ),
              ],
              cancelButton: CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
            ),
          );
    if (kind != null && mounted) {
      Navigator.push(
        context,
        InfoRoute<void>(
          location: SessionLocation('editor', {'kind': kind.name}),
          builder: (_) =>
              EntryEditor(controller: widget.controller, kind: kind),
        ),
      );
    }
  }

  void _sort(EntryKind kind) => Navigator.push(
    context,
    InfoRoute<void>(
      location: SessionLocation('order', {'kind': kind.name}),
      builder: (_) => EntryOrderPage(controller: widget.controller, kind: kind),
    ),
  );

  bool _matches(VaultEntry entry, String text, String digits) {
    if (text.isEmpty) return true;
    for (final field in entry.fields.entries) {
      if (entry.kind == EntryKind.card &&
          (field.key == 'number' || field.key == 'cvv')) {
        continue;
      }
      if (field.value.toLowerCase().contains(text)) return true;
    }
    if (entry.kind != EntryKind.phone || digits.isEmpty) return false;
    final parts = PhoneParts.fromEntry(entry);
    return phoneDigits(parts.international).contains(digits) ||
        parts.national.contains(digits);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final v = widget.controller.vault;
      if (v == null) return const SizedBox();
      final today = _now;
      final searchText = query.trim().toLowerCase();
      final searchDigits = _phoneQuery.hasMatch(searchText)
          ? phoneDigits(searchText)
          : '';
      final deadlines = <String, int>{};
      final kind = tab == 0 ? null : EntryKind.values[tab - 1];
      final ordered = v.orderedEntries(kind: kind);
      final entries = ordered
          .where((e) => _matches(e, searchText, searchDigits))
          .toList();
      final cards = entries.where((e) => e.kind == EntryKind.card).toList();
      final contacts = entries.where((e) => e.kind != EntryKind.card).toList();
      for (final entry in entries) {
        if (entry.kind != EntryKind.phone) continue;
        final deadline = entry.deadline;
        if (deadline != null) {
          deadlines[entry.id] = calendarDaysUntil(deadline, today);
        }
      }
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 14, 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'InfoBox',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.6,
                        ),
                      ),
                    ),
                    if (kind != null && ordered.length > 1)
                      IconAction(
                        key: const ValueKey('sort_entries'),
                        icon: CupertinoIcons.arrow_up_arrow_down,
                        label: '调整顺序',
                        onPressed: widget.controller.busy
                            ? null
                            : () => _sort(kind),
                      ),
                    IconAction(
                      icon: CupertinoIcons.gear_alt,
                      label: '设置',
                      onPressed: () => Navigator.push(
                        context,
                        InfoRoute<void>(
                          location: const SessionLocation('settings'),
                          builder: (_) =>
                              SettingsPage(controller: widget.controller),
                        ),
                      ),
                    ),
                    IconAction(
                      key: const ValueKey('add_entry'),
                      icon: CupertinoIcons.plus,
                      label: '添加',
                      onPressed: add,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: pageInset,
                child: CupertinoSearchTextField(
                  controller: search,
                  placeholder: '搜索',
                  onChanged: (s) => setState(() => query = s),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: ChoiceBar<int>(
                  value: tab,
                  options: const {0: '全部', 1: '银行卡', 2: '邮箱', 3: '手机号'},
                  onChanged: (v) => setState(() => tab = v),
                ),
              ),
              if (widget.controller.error != null)
                Padding(
                  padding: pageInset,
                  child: Text(
                    widget.controller.error!,
                    style: const TextStyle(
                      color: CupertinoColors.systemOrange,
                      fontSize: 13,
                    ),
                  ),
                ),
              Expanded(
                child: MotionSwitch(
                  child: SizedBox.expand(
                    key: ValueKey(tab),
                    child: entries.isEmpty
                        ? EmptyContent(
                            title: searchText.isEmpty
                                ? '暂无${tab == 0 ? '资料' : kindLabel(EntryKind.values[tab - 1])}'
                                : '无搜索结果',
                          )
                        : CustomScrollView(
                            controller: scroll,
                            key: PageStorageKey('category_$tab'),
                            slivers: [
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  20,
                                  24,
                                ),
                                sliver: SliverMainAxisGroup(
                                  slivers: [
                                    ...cardGallerySlivers(
                                      context,
                                      widget.controller,
                                      cards,
                                      expandedGroup: expandedCardGroup,
                                      toggleGroup: (id) => setState(() {
                                        expandedCardGroup =
                                            expandedCardGroup == id ? null : id;
                                      }),
                                      searching: searchText.isNotEmpty,
                                    ),
                                    if (contacts.isNotEmpty)
                                      _contactsSliver(contacts, deadlines),
                                  ],
                                ),
                              ),
                            ],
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
  Widget _contactsSliver(
    List<VaultEntry> entries,
    Map<String, int> deadlines,
  ) => SliverList.builder(
    itemCount: entries.length,
    itemBuilder: (c, i) {
      final entry = entries[i];
      return ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: i == 0 ? const Radius.circular(12) : Radius.zero,
          bottom: i == entries.length - 1
              ? const Radius.circular(12)
              : Radius.zero,
        ),
        child: ColoredBox(
          color: surface(c),
          child: Column(
            children: [
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 72),
                  child: Container(height: .5, color: separator(c)),
                ),
              _row(entry, deadlines[entry.id]),
            ],
          ),
        ),
      );
    },
  );

  Widget _row(VaultEntry e, int? days) {
    final image = widget.controller.vault!.assets[e.imageId];
    final logo = emailLogoAsset(emailLogoId(e));
    final showBelow =
        MediaQuery.sizeOf(context).width < 390 ||
        MediaQuery.textScalerOf(context).scale(12) > 15;
    final countdown = days == null ? null : _RetentionCountdown(days: days);
    final region = e.kind == EntryKind.phone ? PhoneParts.knownRegion(e) : null;
    final subtitle = e.kind == EntryKind.email
        ? (e.title == e.value('address')
              ? e.value('provider')
              : e.value('address'))
        : (e.title == e.value('number')
              ? e.value('carrier')
              : displayPhoneNumber(e));
    return CupertinoListTile(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      leadingSize: 40,
      leadingToTitle: 12,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 40,
          height: 40,
          child: image != null
              ? CroppedImage(bytes: image, x: e.cropX, y: e.cropY, zoom: e.zoom)
              : logo != null
              ? EmailLogo(logo)
              : ColoredBox(
                  color: background(context),
                  child: Icon(
                    e.kind == EntryKind.email
                        ? CupertinoIcons.envelope
                        : CupertinoIcons.device_phone_portrait,
                    color: accent,
                    size: 21,
                  ),
                ),
        ),
      ),
      title: Row(
        children: [
          if (region != null) ...[
            CountryFlag(region: region),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Text(
              e.kind == EntryKind.phone ? displayPhoneTitle(e) : e.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
      subtitle: subtitle.isEmpty && !(showBelow && countdown != null)
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: secondary(context)),
                    ),
                  if (showBelow && countdown != null) countdown,
                ],
              ),
            ),
      additionalInfo: showBelow ? null : countdown,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            key: ValueKey('copy_${e.id}'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => copyEntry(e),
            child: MotionSwitch(
              child: Icon(
                copiedId == e.id
                    ? CupertinoIcons.check_mark
                    : CupertinoIcons.doc_on_doc,
                key: ValueKey(copiedId == e.id),
                size: 19,
                semanticLabel: e.kind == EntryKind.phone
                    ? '复制号码（不含区号）'
                    : '复制邮箱地址',
              ),
            ),
          ),
          const CupertinoListTileChevron(),
        ],
      ),
      onTap: () => open(e),
    );
  }
}

class _RetentionCountdown extends StatelessWidget {
  const _RetentionCountdown({required this.days});
  final int days;

  @override
  Widget build(BuildContext context) {
    final text = switch (days) {
      < 0 => '逾期 ${-days} 天',
      0 => '今天到期',
      _ => '剩 $days 天',
    };
    final warning = days < 0
        ? const CupertinoDynamicColor.withBrightness(
            color: Color(0xffae2525),
            darkColor: Color(0xffff8585),
          )
        : const CupertinoDynamicColor.withBrightness(
            color: Color(0xff935300),
            darkColor: Color(0xffffbf67),
          );
    return Text(
      text,
      semanticsLabel: '保号$text',
      style: TextStyle(
        fontSize: 12,
        fontWeight: days <= 7 ? FontWeight.w500 : FontWeight.w400,
        color: days <= 7
            ? warning.resolveFrom(context)
            : const CupertinoDynamicColor.withBrightness(
                color: Color(0xff62626a),
                darkColor: Color(0xffa9a9b2),
              ).resolveFrom(context),
      ),
    );
  }
}
