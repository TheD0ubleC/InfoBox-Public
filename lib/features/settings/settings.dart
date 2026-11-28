import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../app/controller.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../app/ui.dart';
import '../../app/motion.dart';
import '../../core/backup/backup.dart';
import '../../core/models.dart';
import '../entries/fields.dart';
import '../security/security_page.dart';
import 'display_settings.dart';

Future<Uint8List> _exportJob((Vault, String) args) =>
    BackupCodec().encode(args.$1, args.$2);
Future<Vault> _importJob((Uint8List, String) args) =>
    BackupCodec().decode(args.$1, args.$2);

class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.controller, super.key});
  final VaultController controller;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SessionPageState<SettingsPage> {
  bool working = false;
  String? status;
  ScrollController scroll = ScrollController();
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
    scroll.dispose();
    super.dispose();
  }

  Future<String?> password(bool exporting) async {
    final input = TextEditingController(), again = TextEditingController();
    String? error;
    try {
      return await showInfoDialog<String>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => CupertinoAlertDialog(
            title: Text(exporting ? '设置备份口令' : '备份口令'),
            content: Column(
              children: [
                const SizedBox(height: 12),
                if (exporting)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text('至少 12 个字符，遗失后无法恢复。'),
                  ),
                CupertinoTextField(
                  controller: input,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  placeholder: '口令',
                  padding: const EdgeInsets.all(10),
                ),
                if (exporting)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: CupertinoTextField(
                      controller: again,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      placeholder: '再次输入',
                      padding: const EdgeInsets.all(10),
                    ),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: const TextStyle(color: CupertinoColors.systemRed),
                    ),
                  ),
              ],
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
              CupertinoDialogAction(
                onPressed: () {
                  if (exporting &&
                      (input.text.runes.length < 12 ||
                          input.text != again.text)) {
                    update(() => error = '至少 12 个字符，两次输入一致');
                  } else if (input.text.isNotEmpty) {
                    Navigator.pop(c, input.text);
                  }
                },
                child: const Text('继续'),
              ),
            ],
          ),
        ),
      );
    } finally {
      input.clear();
      again.clear();
      Future<void>.delayed(const Duration(seconds: 1), () {
        input.dispose();
        again.dispose();
      });
    }
  }

  Future<void> export() async {
    if (working) return;
    final pass = await password(true);
    if (pass == null || !mounted) return;
    setState(() {
      working = true;
      status = '正在导出…';
    });
    try {
      final bytes = await compute(_exportJob, (widget.controller.vault!, pass));
      if (!mounted) return;
      final path = await FilePicker.saveFile(
        fileName: 'InfoBox-${dateText(DateTime.now())}.itvault',
        bytes: bytes,
      );
      if (mounted) setState(() => status = path == null ? null : '已导出');
    } catch (_) {
      if (mounted) setState(() => status = '导出失败，请重试');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> import() async {
    if (working) return;
    setState(() {
      working = true;
      status = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['itvault'],
      );
      if (file == null || !mounted) return;
      final size = await file.length();
      if (size == null || size > BackupCodec.maxBytes) {
        throw const FormatException('文件过大');
      }
      if (!mounted) return;
      final pass = await password(false);
      if (pass == null || !mounted) return;
      setState(() => status = '正在读取…');
      final incoming = await compute(_importJob, (
        await file.readAsBytes(),
        pass,
      ));
      if (!mounted) return;
      await Navigator.push(
        context,
        InfoRoute<void>(
          location: const SessionLocation('import'),
          builder: (_) =>
              ImportPreview(controller: widget.controller, incoming: incoming),
        ),
      );
      if (mounted) setState(() => status = null);
    } catch (_) {
      if (mounted) setState(() => status = '口令错误或文件无效');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> reminderSettings() async {
    final v = widget.controller.vault!;
    final days = TextEditingController(text: v.reminderDays.join(',')),
        time = TextEditingController(
          text:
              '${v.reminderHour.toString().padLeft(2, '0')}:${v.reminderMinute.toString().padLeft(2, '0')}',
        );
    String? error;
    await showInfoDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => CupertinoAlertDialog(
          title: const Text('提醒规则'),
          content: Column(
            children: [
              const SizedBox(height: 12),
              CupertinoTextField(
                controller: days,
                prefix: const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text('提前天数', style: TextStyle(fontSize: 13)),
                ),
                padding: const EdgeInsets.all(10),
                placeholder: '30,7,1',
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: time,
                prefix: const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text('提醒时间', style: TextStyle(fontSize: 13)),
                ),
                padding: const EdgeInsets.all(10),
                placeholder: '09:00',
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: const TextStyle(color: CupertinoColors.systemRed),
                  ),
                ),
            ],
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              onPressed: () async {
                final parsed = days.text
                    .split(RegExp(r'[,，]'))
                    .map((d) => int.tryParse(d.trim()))
                    .toList();
                final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$')
                    .firstMatch(time.text);
                if (parsed.isEmpty ||
                    parsed.length > 16 ||
                    parsed.any((d) => d == null || d < 0 || d > 3650) ||
                    m == null) {
                  update(() => error = '天数 0–3650，时间 HH:mm');
                  return;
                }
                try {
                  await widget.controller.commit(
                    v.copy(
                      reminderDays: parsed.cast<int>().toSet().toList(),
                      reminderHour: int.parse(m[1]!),
                      reminderMinute: int.parse(m[2]!),
                    ),
                  );
                  if (c.mounted) Navigator.pop(c);
                } catch (_) {
                  if (c.mounted) update(() => error = '保存失败');
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    days.clear();
    time.clear();
    Future<void>.delayed(const Duration(seconds: 1), () {
      days.dispose();
      time.dispose();
    });
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller, v = c.vault;
      if (v == null) return const SizedBox();
      return CupertinoPageScaffold(
        backgroundColor: background(context),
        navigationBar: const CupertinoNavigationBar(
          previousPageTitle: '返回',
          middle: Text('设置'),
        ),
        child: SafeArea(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              if (c.access != null) ...[
                const SectionLabel('安全'),
                Group(
                  children: [
                    ActionRow(
                      '解锁',
                      onTap: () => Navigator.push(
                        context,
                        InfoRoute<void>(
                          location: const SessionLocation('security'),
                          builder: (_) => SecurityPage(controller: c),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SectionLabel('外观'),
              Panel(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ChoiceBar<String>(
                    value: v.theme,
                    options: const {
                      'system': '跟随系统',
                      'light': '浅色',
                      'dark': '深色',
                    },
                    onChanged: (value) {
                      if (!working) {
                        perform(context, () => c.commit(v.copy(theme: value)));
                      }
                    },
                  ),
                ),
              ),
              const SectionLabel('显示'),
              DisplaySettings(controller: c, enabled: !working && !c.busy),
              const SectionLabel('提醒'),
              Group(
                children: [
                  ActionRow(
                    '通知',
                    value: c.notificationStatus,
                    onTap: working
                        ? null
                        : () => perform(context, () async {
                            await c.reminders.requestPermission();
                            await c.reschedule();
                            if (mounted) setState(() {});
                          }),
                  ),
                  ActionRow(
                    '提前提醒',
                    value: '${v.reminderDays.join('、')} 天',
                    onTap: working ? null : reminderSettings,
                  ),
                  ActionRow(
                    '提醒时间',
                    value:
                        '${v.reminderHour.toString().padLeft(2, '0')}:${v.reminderMinute.toString().padLeft(2, '0')}',
                    onTap: working ? null : reminderSettings,
                  ),
                ],
              ),
              const SectionLabel('备份'),
              Group(
                children: [
                  ActionRow(
                    '导出备份',
                    value: v.assets.isEmpty ? null : '含 ${v.assets.length} 张图片',
                    onTap: working ? null : export,
                    trailing: const Icon(
                      CupertinoIcons.square_arrow_up,
                      size: 21,
                      color: accent,
                    ),
                  ),
                  ActionRow(
                    '导入备份',
                    onTap: working ? null : import,
                    trailing: const Icon(
                      CupertinoIcons.square_arrow_down,
                      size: 21,
                      color: accent,
                    ),
                  ),
                ],
              ),
              MotionSwitch(
                child: status == null
                    ? const SizedBox.shrink()
                    : Padding(
                        key: ValueKey(status),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Row(
                          children: [
                            if (working)
                              const Padding(
                                padding: EdgeInsets.only(right: 10),
                                child: CupertinoActivityIndicator(radius: 8),
                              ),
                            Text(
                              status!,
                              style: TextStyle(
                                color: secondary(context),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 24),
              Group(
                children: [ActionRow('锁定', color: accent, onTap: c.lock)],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class ImportPreview extends StatefulWidget {
  const ImportPreview({
    required this.controller,
    required this.incoming,
    super.key,
  });
  final VaultController controller;
  final Vault incoming;
  @override
  State<ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<ImportPreview>
    with SessionPageState<ImportPreview> {
  bool replace = false, saving = false;
  final takeIncoming = <String>{};
  @override
  Map<String, dynamic> captureSession() => {
    'incoming': widget.incoming.toJson(),
    'replace': replace,
    'takeIncoming': takeIncoming.toList(),
  };
  @override
  void restoreSession(Map<String, dynamic> value) {
    replace = value['replace'] as bool? ?? false;
    takeIncoming.addAll(
      List<String>.from(value['takeIncoming'] as List? ?? []),
    );
  }

  Future<void> apply() async {
    if (saving) return;
    if (replace && !await confirm(context, '替换所有资料？', '现有资料将被备份内容替换。')) return;
    if (!mounted) return;
    setState(() => saving = true);
    await perform(context, () async {
      final next = replace
          ? widget.incoming
          : mergeVaults(
              widget.controller.vault!,
              widget.incoming,
              takeIncoming,
            );
      await widget.controller.commit(next);
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final rows = previewMerge(widget.controller.vault!, widget.incoming);
    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: const CupertinoNavigationBar(
        previousPageTitle: '返回',
        middle: Text('导入预览'),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: ChoiceBar<bool>(
                value: replace,
                options: const {false: '合并', true: '替换'},
                onChanged: (v) {
                  if (!saving) setState(() => replace = v);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 13, color: secondary(context)),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    if (replace)
                      Text('资料 ${widget.incoming.active.length}')
                    else ...[
                      Text(
                        '新增 ${rows.where((r) => r.action == MergeAction.add).length}',
                      ),
                      Text(
                        '更新 ${rows.where((r) => r.action == MergeAction.update).length}',
                      ),
                      Text(
                        '冲突 ${rows.where((r) => r.action == MergeAction.conflict).length}',
                      ),
                    ],
                    if (widget.incoming.assets.isNotEmpty)
                      Text('图片 ${widget.incoming.assets.length}'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: rows.length,
                itemBuilder: (c, i) {
                  final row = rows[i],
                      conflict = row.action == MergeAction.conflict && !replace;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Group(
                      children: [
                        ActionRow(
                          row.incoming.deleted ? '已删除的资料' : row.incoming.title,
                          value: replace
                              ? null
                              : switch (row.action) {
                                  MergeAction.add => '新增',
                                  MergeAction.update => '更新',
                                  MergeAction.conflict => '冲突',
                                  MergeAction.unchanged => '不变',
                                },
                          onTap: () => Navigator.push(
                            context,
                            InfoRoute<void>(
                              location: SessionLocation('version', {
                                'incoming': row.incoming.toJson(),
                                'local': row.local?.toJson(),
                                'action': row.action.name,
                              }),
                              builder: (_) => _VersionPage(row: row),
                            ),
                          ),
                        ),
                        if (conflict)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                            child: ChoiceBar<bool>(
                              value: takeIncoming.contains(row.incoming.id),
                              options: const {false: '保留本机', true: '使用导入'},
                              onChanged: (v) {
                                if (!saving) {
                                  setState(() {
                                    if (v) {
                                      takeIncoming.add(row.incoming.id);
                                    } else {
                                      takeIncoming.remove(row.incoming.id);
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoButton.filled(
                  borderRadius: BorderRadius.circular(12),
                  onPressed: saving ? null : apply,
                  child: saving
                      ? const CupertinoActivityIndicator(
                          color: CupertinoColors.white,
                        )
                      : const Text('导入'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget resumeVersionPage(Map<String, dynamic> value) => _VersionPage(
  row: MergeRow(
    VaultEntry.fromJson(Map<String, dynamic>.from(value['incoming'])),
    value['local'] == null
        ? null
        : VaultEntry.fromJson(Map<String, dynamic>.from(value['local'])),
    MergeAction.values.byName(value['action'] as String),
  ),
);

class _VersionPage extends StatelessWidget {
  const _VersionPage({required this.row});
  final MergeRow row;
  @override
  Widget build(BuildContext context) {
    final specs = {for (final f in fieldsFor(row.incoming.kind)) f.key: f};
    final keys = {
      ...?row.local?.fields.keys,
      ...row.incoming.fields.keys,
    }.where((k) => row.local?.value(k) != row.incoming.value(k));
    String value(VaultEntry? e, String key) {
      final s = e?.value(key) ?? '';
      if (s.isEmpty) return '—';
      if (key == 'cardDesign') return '已设置';
      if (specs[key]?.secret == true) return '•••• ••••';
      return s;
    }

    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: const CupertinoNavigationBar(
        previousPageTitle: '返回',
        middle: Text('版本差异'),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            const SectionLabel('状态'),
            Group(
              children: [
                ActionRow(
                  '本机',
                  value: row.local == null
                      ? '不存在'
                      : row.local!.deleted
                      ? '已删除'
                      : dateText(row.local!.updatedAt.toLocal()),
                ),
                ActionRow(
                  '导入',
                  value: row.incoming.deleted
                      ? '已删除'
                      : dateText(row.incoming.updatedAt.toLocal()),
                ),
              ],
            ),
            for (final key in keys) ...[
              SectionLabel(
                specs[key]?.label ??
                    switch (key) {
                      'deadlineMode' => '截止日期模式',
                      'reminders' => '提醒',
                      'cardDesign' => '卡面布局',
                      'iconSource' => '图标来源',
                      'countryCode' => '国家或地区',
                      'dialCode' => '国际区号',
                      'nationalNumber' => '号码',
                      _ => key,
                    },
              ),
              Group(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _value(context, '本机', value(row.local, key)),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _value(context, '导入', value(row.incoming, key)),
                  ),
                ],
              ),
            ],
            if (row.local?.imageId != row.incoming.imageId) ...[
              const SectionLabel('图片'),
              const Group(children: [ActionRow('图片已更改')]),
            ],
            if (row.local?.links.join(',') != row.incoming.links.join(',')) ...[
              const SectionLabel('关联'),
              Group(
                children: [
                  ActionRow('本机', value: '${row.local?.links.length ?? 0} 项'),
                  ActionRow('导入', value: '${row.incoming.links.length} 项'),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _value(BuildContext c, String label, String text) => Align(
    alignment: Alignment.centerLeft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: secondary(c))),
        const SizedBox(height: 6),
        Text(text, style: const TextStyle(fontSize: 15)),
      ],
    ),
  );
}
