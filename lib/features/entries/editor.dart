import 'dart:convert';

import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../app/controller.dart';
import '../../app/ui.dart';
import '../../app/motion.dart';
import '../../app/route.dart';
import '../../app/session_navigation.dart';
import '../../core/models.dart';
import '../../core/card_design.dart';
import '../../core/card_scan.dart';
import '../../core/platform_card_scan.dart';
import '../../core/contacts/phone_number.dart';
import '../../core/contacts/email_presets.dart';
import '../../core/contacts/site_icon.dart';
import '../../core/security/platform_security.dart';
import '../cards/card_face.dart';
import '../cards/design_controls.dart';
import 'fields.dart';
import 'pickers.dart';
import 'email_logo.dart';

Future<Uint8List> fetchSiteIcon(String url) => SiteIconService().fetch(url);

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    required this.controller,
    required this.kind,
    this.entry,
    this.iconLoader,
    this.cardScanner,
    super.key,
  });
  final VaultController controller;
  final EntryKind kind;
  final VaultEntry? entry;
  final Future<Uint8List> Function(String)? iconLoader;
  final CardScanLoader? cardScanner;
  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor>
    with SessionPageState<EntryEditor> {
  late final inputs = {
    for (final f in fieldsFor(widget.kind))
      f.key: TextEditingController(text: widget.entry?.value(f.key) ?? ''),
  };
  late String? imageId = widget.entry?.imageId;
  late String iconSource = widget.entry?.value('iconSource') ?? '';
  late String presetLogo = emailLogoId(widget.entry);
  Uint8List? imported;
  late double x = widget.entry?.cropX ?? 0,
      y = widget.entry?.cropY ?? 0,
      zoom = widget.entry?.zoom ?? 1;
  late bool auto = widget.entry?.value('deadlineMode') == 'auto',
      reminders = widget.entry?.value('reminders') != 'off';
  late Set<String> links = {...?widget.entry?.links};
  late CardDesign design = CardDesign.decode(
    widget.entry?.value('cardDesign') ?? '',
  );
  late PhoneRegion region = widget.entry == null
      ? PhoneParts.byIso('CN')
      : PhoneParts.fromEntry(widget.entry!).region;
  late EmailPreset? preset = presetForAddress(inputs['address']?.text ?? '');
  String draftId = uuid.v4();
  final addressFocus = FocusNode();
  CardField selected = CardField.number;
  int cardTab = 0, requestId = 0;
  bool saving = false,
      scanning = false,
      cropping = false,
      cvvVisible = false,
      fetching = false,
      normalizing = false;
  String? error, iconError;
  bool restoring = false;
  ScrollController scroll = ScrollController();
  @override
  Map<String, dynamic> captureSession() => {
    'inputs': {for (final e in inputs.entries) e.key: e.value.text},
    'selections': {
      for (final e in inputs.entries)
        e.key: [e.value.selection.baseOffset, e.value.selection.extentOffset],
    },
    'imageId': imageId,
    'iconSource': iconSource,
    'presetLogo': presetLogo,
    'imported': imported == null ? null : base64Encode(imported!),
    'x': x,
    'y': y,
    'zoom': zoom,
    'auto': auto,
    'reminders': reminders,
    'links': links.toList(),
    'design': design.encode(),
    'region': region.iso,
    'selected': selected.name,
    'cardTab': cardTab,
    'draftId': draftId,
    'baseRevision': widget.entry?.revision,
    'cropping': cropping,
    'scroll': scroll.hasClients ? scroll.positions.last.pixels : 0,
  };
  @override
  void restoreSession(Map<String, dynamic> value) {
    restoring = true;
    normalizing = true;
    try {
      region = PhoneParts.byIso(value['region'] as String? ?? 'CN');
      final fields = Map<String, dynamic>.from(value['inputs'] as Map? ?? {});
      final selections = Map<String, dynamic>.from(
        value['selections'] as Map? ?? {},
      );
      for (final e in fields.entries) {
        final input = inputs[e.key];
        if (input == null) continue;
        final text = e.value as String, selection = selections[e.key] as List?;
        input.value = TextEditingValue(
          text: text,
          selection: selection == null
              ? TextSelection.collapsed(offset: text.length)
              : TextSelection(
                  baseOffset: (selection[0] as int).clamp(0, text.length),
                  extentOffset: (selection[1] as int).clamp(0, text.length),
                ),
        );
      }
      imageId = value['imageId'] as String?;
      iconSource = value['iconSource'] as String? ?? '';
      presetLogo = value['presetLogo'] as String? ?? emailLogoId(widget.entry);
      imported = value['imported'] == null
          ? null
          : base64Decode(value['imported'] as String);
      x = (value['x'] as num).toDouble();
      y = (value['y'] as num).toDouble();
      zoom = (value['zoom'] as num).toDouble();
      auto = value['auto'] as bool;
      reminders = value['reminders'] as bool;
      links = Set<String>.from(value['links'] as List);
      design = CardDesign.decode(value['design'] as String);
      selected = CardField.values.byName(value['selected'] as String);
      cardTab = value['cardTab'] as int;
      draftId = value['draftId'] as String;
      cropping = value['cropping'] as bool? ?? false;
      cvvVisible = false;
      preset = presetForAddress(inputs['address']?.text ?? '');
      scroll.dispose();
      scroll = ScrollController(
        initialScrollOffset: (value['scroll'] as num? ?? 0).toDouble(),
      );
    } finally {
      restoring = false;
      normalizing = false;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.kind == EntryKind.phone && widget.entry != null) {
      inputs['number']!.text = PhoneParts.fromEntry(widget.entry!).national;
    }
    if (widget.kind == EntryKind.phone) inputs['country']!.text = region.name;
    for (final c in inputs.values) {
      c.addListener(refresh);
    }
    if (widget.kind == EntryKind.phone) {
      inputs['number']!.addListener(normalizePhonePaste);
    }
  }

  void refresh() {
    if (!restoring && mounted) {
      setState(() {});
      sessionChanged();
    }
  }

  void normalizePhonePaste() {
    if (normalizing) return;
    final raw = inputs['number']!.text;
    if ((raw.startsWith('+') || raw.startsWith('00')) &&
        phoneDigits(raw).length >= 5) {
      final parsed = PhoneParts.parse(raw, preferred: region);
      normalizing = true;
      region = parsed.region;
      inputs['country']!.text = region.name;
      inputs['number']!.value = TextEditingValue(
        text: parsed.national,
        selection: TextSelection.collapsed(offset: parsed.national.length),
      );
      normalizing = false;
    }
  }

  @override
  void dispose() {
    if (scanning && Platform.isIOS && widget.cardScanner == null) {
      cancelVisionCardScan().catchError((_) {});
    }
    requestId++;
    addressFocus.dispose();
    scroll.dispose();
    for (final c in inputs.values) {
      c.removeListener(refresh);
      c.dispose();
    }
    imported = null;
    super.dispose();
  }

  Map<String, String> values() {
    final fields = {
      ...?widget.entry?.fields,
      for (final e in inputs.entries) e.key: e.value.text.trim(),
      'deadlineMode': auto ? 'auto' : 'manual',
      'reminders': reminders ? 'on' : 'off',
      'iconSource': iconSource,
      if (widget.kind == EntryKind.email) 'presetLogo': presetLogo,
    };
    if (widget.kind == EntryKind.card) fields['cardDesign'] = design.encode();
    if (widget.kind == EntryKind.phone) {
      final national = phoneDigits(inputs['number']!.text);
      fields.addAll({
        'country': region.name,
        'countryCode': region.iso,
        'dialCode': region.dialCode,
        'nationalNumber': national,
        'number': PhoneParts(region, national).international,
      });
    }
    return fields;
  }

  VaultEntry draft() => VaultEntry(
    id: widget.entry?.id ?? draftId,
    kind: widget.kind,
    revision: widget.entry?.revision ?? draftId,
    updatedAt: widget.entry?.updatedAt ?? DateTime.now().toUtc(),
    fields: values(),
    imageId: imageId,
    cropX: x,
    cropY: y,
    zoom: zoom,
  );
  Future<void> pickRegion() async {
    final value = await Navigator.push<PhoneRegion>(
      context,
      InfoRoute(builder: (_) => const RegionPicker()),
    );
    if (value != null && mounted) {
      setState(() {
        region = value;
        inputs['country']!.text = value.name;
      });
    }
  }

  Future<void> pickPreset() async {
    final p = await Navigator.push<EmailPreset>(
      context,
      InfoRoute(builder: (_) => const EmailPresetPicker()),
    );
    if (p == null || !mounted) return;
    if (p.domains.isEmpty) {
      final text = TextEditingController(text: inputs['provider']!.text);
      final result = await showInfoDialog<String>(
        context: context,
        builder: (c) => CupertinoAlertDialog(
          title: const Text('服务商'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CupertinoTextField(controller: text, placeholder: '名称'),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(c, text.text.trim()),
              child: const Text('好'),
            ),
          ],
        ),
      );
      Future<void>.delayed(const Duration(seconds: 1), text.dispose);
      if (result != null && mounted) {
        setState(() {
          inputs['provider']!.text = result;
          preset = null;
          presetLogo = '';
        });
      }
      return;
    }
    setState(() {
      preset = p;
      presetLogo = p.id;
      inputs['provider']!.text = p.name;
      useDomain(p);
      inputs['website']!.text = p.site;
      if (iconSource.isNotEmpty && iconSource != p.site) {
        imageId = null;
        imported = null;
        iconSource = '';
      }
    });
  }

  void useDomain(EmailPreset provider, [String? domain]) {
    final input = inputs['address']!;
    final local = input.text.trim().split('@').first;
    input.value = TextEditingValue(
      text: provider.address(input.text, domain),
      selection: TextSelection.collapsed(offset: local.length),
    );
    addressFocus.requestFocus();
  }

  Future<void> fetchIcon() async {
    if (fetching) return;
    final url = inputs['website']!.text.trim(), ticket = ++requestId;
    setState(() {
      fetching = true;
      iconError = null;
    });
    try {
      final bytes =
          await (widget.iconLoader?.call(url) ?? compute(fetchSiteIcon, url))
              .timeout(const Duration(seconds: 25));
      if (!mounted ||
          ticket != requestId ||
          inputs['website']!.text.trim() != url) {
        return;
      }
      setState(() {
        imported = bytes;
        imageId = uuid.v4();
        iconSource = url;
        x = 0;
        y = 0;
        zoom = 1;
      });
    } catch (_) {
      if (mounted && ticket == requestId) {
        setState(() => iconError = '未找到图标，可选择图片');
      }
    } finally {
      if (mounted && ticket == requestId) setState(() => fetching = false);
    }
  }

  Future<void> pickImage() async {
    await perform(context, () async {
      Uint8List? bytes;
      if (Platform.isIOS) {
        final source = await showInfoActions<String>(
          context: context,
          builder: (c) => CupertinoActionSheet(
            actions: [
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(c, 'photos'),
                child: const Text('相册'),
              ),
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(c, 'files'),
                child: const Text('文件'),
              ),
            ],
            cancelButton: CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
          ),
        );
        if (source == null || !mounted) return;
        bytes = await native.invokeMethod<Uint8List>('pickImage', {
          'source': source,
        });
      } else {
        final f = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        );
        if (f == null) return;
        final length = await f.length();
        if (length == null || length > 12 * 1024 * 1024) {
          throw const FormatException('图片过大');
        }
        bytes = await f.readAsBytes();
      }
      if (bytes == null) return;
      if (bytes.length > 12 * 1024 * 1024) throw const FormatException('图片过大');
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width * descriptor.height > 24000000) {
            throw const FormatException('图片过大');
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
      if (mounted) {
        setState(() {
          imported = bytes;
          imageId = uuid.v4();
          iconSource = '';
          x = 0;
          y = 0;
          zoom = 1;
          cropping = true;
        });
      }
    });
  }

  Future<void> save() async {
    if (saving || scanning || fetching) return;
    final fields = values();
    final invalid = validateFields(widget.kind, fields);
    if (invalid != null) {
      setState(() {
        error = invalid;
        cardTab = 0;
      });
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final e = (widget.entry ?? draft()).edit(
        fields: fields,
        imageId: imageId,
        removeImage: imageId == null,
        cropX: x,
        cropY: y,
        zoom: zoom,
        links: links.toList(),
      );
      await widget.controller.saveEntry(e, image: imported);
      await widget.controller.clearEditorCheckpoint();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => error = '保存失败，请重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> scanCard() async {
    if (scanning || saving || !widget.controller.unlocked) return;
    final epoch = widget.controller.epoch;
    const dialogText = TextStyle(fontFamily: 'InfoBox Sans');
    bool sameSession() =>
        widget.controller.unlocked && widget.controller.epoch == epoch;
    final source = await showInfoActions<CardScanSource>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(c, CardScanSource.live),
            child: const Text('实时扫描', style: dialogText),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(c, CardScanSource.camera),
            child: const Text('拍照', style: dialogText),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(c, CardScanSource.photos),
            child: const Text('从相册选择', style: dialogText),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消', style: dialogText),
        ),
      ),
    );
    if (source == null || !mounted || !sameSession()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      scanning = true;
      error = null;
    });
    try {
      final lines = await (widget.cardScanner ?? scanCardWithVision)(source);
      if (!mounted ||
          !sameSession() ||
          lines == null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final recognized = CardScanFields.fromLines(lines);
      final fields = recognized.fields;
      if (fields.isEmpty) {
        setState(() => error = '未识别到卡片信息，请对准卡号后重试。');
        return;
      }
      final changed = Map.of(fields)
        ..removeWhere((key, value) => inputs[key]!.text.trim() == value);
      if (changed.isEmpty) {
        setState(
          () => error = recognized.numberChecksumValid == false
              ? '卡号校验未通过，请核对。'
              : '识别结果与已填信息一致。',
        );
        return;
      }
      final hasExisting = changed.keys.any(
        (key) => inputs[key]!.text.trim().isNotEmpty,
      );
      final hasBlank = changed.keys.any(
        (key) => inputs[key]!.text.trim().isEmpty,
      );
      setState(() => scanning = false);
      const labels = {'number': '卡号', 'expiry': '有效期', 'holder': '持卡人'};
      final replace = await showInfoDialog<bool>(
        context: context,
        builder: (c) => CupertinoAlertDialog(
          title: const Text('识别结果', style: dialogText),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                for (final item in changed.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: item.key == 'number'
                        ? Column(
                            children: [
                              const Text('卡号', style: dialogText),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  groupCardDigits(item.value),
                                  style: const TextStyle(
                                    fontFamily: 'InfoBox Mono',
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(
                            '${labels[item.key]}  ${item.value}',
                            style: dialogText,
                          ),
                  ),
                if (recognized.numberChecksumValid == false &&
                    changed.containsKey('number'))
                  Text(
                    '卡号校验未通过，请核对。',
                    style: dialogText.copyWith(
                      color: CupertinoColors.systemOrange,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消', style: dialogText),
            ),
            if (hasBlank)
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(c, false),
                child: Text(hasExisting ? '填入空白项' : '填入', style: dialogText),
              ),
            if (hasExisting)
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('替换已填项', style: dialogText),
              ),
          ],
        ),
      );
      if (replace == null || !mounted || !sameSession()) return;
      for (final item in changed.entries) {
        final field = inputs[item.key]!;
        if (replace || field.text.trim().isEmpty) field.text = item.value;
      }
    } on PlatformException catch (e) {
      if (!mounted || !sameSession()) return;
      setState(() {
        error = switch (e.code) {
          'camera_denied' => '请在系统设置中允许相机访问，或从相册选择。',
          'camera_unavailable' => '相机不可用，请从相册选择。',
          'scan_image_unavailable' => '无法读取这张照片，请换一张重试。',
          _ => '未能扫描卡片，请重试。',
        };
      });
    } catch (_) {
      if (mounted && sameSession()) {
        setState(() => error = '未能扫描卡片，请重试。');
      }
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = imported ?? widget.controller.vault?.assets[imageId];
    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: CupertinoNavigationBar(
        previousPageTitle: '返回',
        middle: Text(
          '${widget.entry == null ? '添加' : '编辑'}${kindLabel(widget.kind)}',
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: saving || scanning || fetching ? null : save,
          child: saving ? const CupertinoActivityIndicator() : const Text('保存'),
        ),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (c, box) => Column(
            children: [
              if (widget.kind == EntryKind.card) ...[
                SizedBox(
                  height: math.min(238, box.maxHeight * .34),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 85.6 / 53.98,
                        child: CardFace(
                          entry: draft(),
                          image: image,
                          design: design,
                          selected: cardTab == 1 ? selected : null,
                          onSelect: cardTab == 1
                              ? (v) => setState(() => selected = v)
                              : null,
                          onMove: cardTab == 1
                              ? (field, dx, dy) {
                                  final e = design.element(field);
                                  setState(
                                    () => design = design.update(
                                      e.copy(
                                        x: (e.x + dx).clamp(0, 1),
                                        y: (e.y + dy).clamp(0, 1),
                                      ),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: ChoiceBar<int>(
                    value: cardTab,
                    options: const {0: '资料', 1: '卡面布局'},
                    onChanged: (v) => setState(() => cardTab = v),
                  ),
                ),
              ],
              Expanded(
                child: ListView(
                  controller: scroll,
                  key: ValueKey('editor_tab_$cardTab'),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                  children: cardTab == 1 && widget.kind == EntryKind.card
                      ? [
                          CardDesignControls(
                            design: design,
                            networkName: inputs['network']!.text,
                            selected: selected,
                            onSelect: (v) => setState(() => selected = v),
                            onChanged: (v) {
                              setState(() => design = v);
                              sessionChanged();
                            },
                          ),
                          _imageControls(image),
                        ]
                      : [
                          if (error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                error!,
                                style: const TextStyle(
                                  color: CupertinoColors.systemRed,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          if (widget.kind == EntryKind.card &&
                              (Platform.isIOS ||
                                  widget.cardScanner != null)) ...[
                            const SizedBox(height: 12),
                            Group(
                              children: [
                                ActionRow(
                                  '扫描卡片',
                                  key: const ValueKey('scan_card'),
                                  color: accent,
                                  onTap: scanning || saving ? null : scanCard,
                                  trailing: scanning
                                      ? const CupertinoActivityIndicator()
                                      : const Icon(
                                          CupertinoIcons.viewfinder,
                                          size: 22,
                                          color: accent,
                                        ),
                                ),
                              ],
                            ),
                          ],
                          const SectionLabel('基本信息'),
                          if (widget.kind == EntryKind.card)
                            _fields([
                              'name',
                              'bank',
                              'network',
                              'cardType',
                              'country',
                            ]),
                          if (widget.kind == EntryKind.email)
                            Group(
                              children: [
                                ActionRow(
                                  key: const ValueKey('provider_picker'),
                                  '服务商',
                                  value: inputs['provider']!.text.isEmpty
                                      ? '选择'
                                      : inputs['provider']!.text,
                                  onTap: pickPreset,
                                ),
                                _field('address'),
                                if (preset != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      0,
                                      8,
                                      6,
                                    ),
                                    child: Wrap(
                                      children: [
                                        for (final domain in preset!.domains)
                                          CupertinoButton(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            minimumSize: const Size(0, 32),
                                            onPressed: () =>
                                                useDomain(preset!, domain),
                                            child: Text(
                                              '@$domain',
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                _field('name'),
                              ],
                            ),
                          if (widget.kind == EntryKind.phone)
                            Group(
                              children: [
                                ActionRow(
                                  key: const ValueKey('region_picker'),
                                  '国家或地区',
                                  value: '${region.name} ${region.dialCode}',
                                  onTap: pickRegion,
                                ),
                                for (final key in [
                                  'number',
                                  'name',
                                  'carrier',
                                  'underlyingNetwork',
                                  'sim',
                                ])
                                  _field(key),
                              ],
                            ),
                          if (widget.kind == EntryKind.card) ...[
                            const SectionLabel('卡片信息'),
                            _fields(['number', 'holder', 'expiry', 'cvv']),
                          ],
                          if (widget.kind == EntryKind.email) ...[
                            const SectionLabel('恢复信息'),
                            _fields(['recovery', 'linkedPhone']),
                          ],
                          if (widget.kind == EntryKind.phone) ...[
                            const SectionLabel('套餐'),
                            _fields(['plan', 'planExpiry']),
                            const SectionLabel('保号'),
                            Group(
                              children: [
                                ActionRow(
                                  '自动计算截止日期',
                                  trailing: CupertinoSwitch(
                                    value: auto,
                                    onChanged: (v) => setState(() => auto = v),
                                  ),
                                ),
                                _field('lastAction'),
                                _field('cycle'),
                                MotionExpand(
                                  open: !auto,
                                  child: _field('deadline'),
                                ),
                                ActionRow(
                                  '提醒',
                                  trailing: CupertinoSwitch(
                                    value: reminders,
                                    onChanged: (v) =>
                                        setState(() => reminders = v),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          _imageControls(image),
                          const SectionLabel('备注'),
                          Panel(
                            child: CupertinoTextField(
                              key: const ValueKey('field_notes'),
                              controller: inputs['notes'],
                              placeholder: '选填',
                              maxLines: 4,
                              maxLength: 20000,
                              decoration: null,
                              padding: const EdgeInsets.all(16),
                              style: CupertinoTheme.of(context)
                                  .textTheme
                                  .textStyle,
                              autocorrect: false,
                            ),
                          ),
                          if (widget.controller.vault!.active.any(
                            (e) => e.id != widget.entry?.id,
                          )) ...[
                            const SectionLabel('关联'),
                            Group(
                              children: [
                                for (final e
                                    in widget.controller.vault!.active.where(
                                      (e) => e.id != widget.entry?.id,
                                    ))
                                  ActionRow(
                                    e.title,
                                    trailing: CupertinoSwitch(
                                      value: links.contains(e.id),
                                      onChanged: (v) => setState(() {
                                        if (v) {
                                          links.add(e.id);
                                        } else {
                                          links.remove(e.id);
                                        }
                                      }),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imageControls(Uint8List? image) {
    final logo = emailLogoAsset(presetLogo);
    final hasImage = image != null || logo != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(widget.kind == EntryKind.card ? '卡面图片' : '站点图标'),
        Group(
          children: [
            if (widget.kind != EntryKind.card) ...[
              _field('website'),
              ActionRow(
                '获取图标',
                color: accent,
                trailing: fetching
                    ? const CupertinoActivityIndicator()
                    : const Icon(
                        CupertinoIcons.arrow_down_circle,
                        color: accent,
                        size: 22,
                      ),
                onTap: fetching ? null : fetchIcon,
              ),
            ],
            if (hasImage)
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  height: widget.kind == EntryKind.card ? 100 : 64,
                  child: AspectRatio(
                    aspectRatio: widget.kind == EntryKind.card
                        ? 85.6 / 53.98
                        : 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: image != null
                          ? CroppedImage(bytes: image, x: x, y: y, zoom: zoom)
                          : EmailLogo(logo!),
                    ),
                  ),
                ),
              ),
            ActionRow(
              hasImage ? '替换图片' : '选择图片',
              color: accent,
              onTap: pickImage,
            ),
            if (image != null) ...[
              ActionRow(
                '调整裁剪',
                trailing: AnimatedRotation(
                  turns: cropping ? .25 : 0,
                  duration: motionTime(context),
                  curve: motionCurve,
                  child: const CupertinoListTileChevron(),
                ),
                onTap: () => setState(() => cropping = !cropping),
              ),
              MotionExpand(
                open: cropping,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      _slider(
                        '缩放',
                        zoom,
                        1,
                        3,
                        (v) => setState(() => zoom = v),
                      ),
                      _slider('水平', x, -1, 1, (v) => setState(() => x = v)),
                      _slider('垂直', y, -1, 1, (v) => setState(() => y = v)),
                    ],
                  ),
                ),
              ),
            ],
            if (hasImage)
              ActionRow(
                '移除图片',
                color: CupertinoColors.systemRed,
                onTap: () {
                  setState(() {
                    imported = null;
                    imageId = null;
                    iconSource = '';
                    presetLogo = '';
                    cropping = false;
                  });
                  sessionChanged();
                },
              ),
          ],
        ),
        if (iconError != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              iconError!,
              style: const TextStyle(
                fontSize: 12,
                color: CupertinoColors.systemOrange,
              ),
            ),
          ),
      ],
    );
  }

  Widget _fields(List<String> keys) =>
      Group(children: [for (final key in keys) _field(key)]);
  Widget _field(String key) {
    final spec = fieldsFor(widget.kind).firstWhere((f) => f.key == key),
        controller = inputs[key]!;
    if (spec.choices != null) {
      return ActionRow(
        spec.label,
        value: controller.text.isEmpty ? '选择' : controller.text,
        onTap: () async {
          final result = await showInfoActions<String>(
            context: context,
            builder: (c) => CupertinoActionSheet(
              actions: [
                for (final value in spec.choices!)
                  CupertinoActionSheetAction(
                    onPressed: () => Navigator.pop(c, value),
                    child: Text(value),
                  ),
              ],
              cancelButton: CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
            ),
          );
          if (result != null && mounted) controller.text = result;
        },
      );
    }
    final secret = key == 'cvv' && !cvvVisible;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          SizedBox(
            width: key == 'number' && widget.kind == EntryKind.phone ? 82 : 112,
            child: Text(spec.label, style: const TextStyle(fontSize: 15)),
          ),
          if (key == 'number' && widget.kind == EntryKind.phone)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 8),
              minimumSize: const Size(44, 44),
              onPressed: pickRegion,
              child: Text(
                region.dialCode,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          Expanded(
            child: CupertinoTextField(
              key: ValueKey('field_$key'),
              focusNode: key == 'address' ? addressFocus : null,
              controller: controller,
              placeholder: spec.hint.isNotEmpty
                  ? spec.hint
                  : spec.required
                  ? '必填'
                  : '选填',
              decoration: null,
              padding: const EdgeInsets.symmetric(vertical: 15),
              style: CupertinoTheme.of(context).textTheme.textStyle
                  .copyWith(fontSize: 15),
              obscureText: secret,
              enableInteractiveSelection: !secret,
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              maxLength: 1000,
              keyboardType: widget.kind == EntryKind.phone && key == 'number'
                  ? TextInputType.phone
                  : spec.secret || key == 'cycle'
                  ? TextInputType.number
                  : ['address', 'recovery'].contains(key)
                  ? TextInputType.emailAddress
                  : key == 'website'
                  ? TextInputType.url
                  : TextInputType.text,
            ),
          ),
          if (key == 'cvv')
            IconAction(
              key: const ValueKey('toggle_cvv'),
              icon: cvvVisible ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
              label: '显示或隐藏安全码',
              onPressed: () => setState(() => cvvVisible = !cvvVisible),
            ),
        ],
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> changed,
  ) => Row(
    children: [
      SizedBox(
        width: 40,
        child: Text(
          label,
          style: TextStyle(fontSize: 13, color: secondary(context)),
        ),
      ),
      Expanded(
        child: CupertinoSlider(
          value: value,
          min: min,
          max: max,
          onChanged: changed,
        ),
      ),
    ],
  );
}
