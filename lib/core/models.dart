import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'card_design.dart';
import 'display_preferences.dart';

const uuid = Uuid();

enum EntryKind { card, email, phone }

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
String dateText(DateTime? d) => d == null
    ? ''
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime? parseDate(String? s) {
  if (s == null || s.isEmpty) return null;
  final d = DateTime.tryParse(s);
  return d != null && dateText(d) == s ? d : null;
}

DateTime addCalendarDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);
int calendarDaysUntil(DateTime d, DateTime now) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

class VaultEntry {
  VaultEntry({
    required this.id,
    required this.kind,
    required this.revision,
    required this.updatedAt,
    required Map<String, String> fields,
    List<String> ancestors = const [],
    List<String> links = const [],
    this.deleted = false,
    this.imageId,
    this.cropX = 0,
    this.cropY = 0,
    this.zoom = 1,
  }) : fields = Map.unmodifiable(fields),
       ancestors = List.unmodifiable(ancestors),
       links = List.unmodifiable(links);
  factory VaultEntry.create(EntryKind kind, Map<String, String> fields) =>
      VaultEntry(
        id: uuid.v4(),
        kind: kind,
        revision: uuid.v4(),
        updatedAt: DateTime.now().toUtc(),
        fields: fields,
      );
  final String id, revision;
  final EntryKind kind;
  final DateTime updatedAt;
  final Map<String, String> fields;
  final List<String> ancestors, links;
  final bool deleted;
  final String? imageId;
  final double cropX, cropY, zoom;
  String get title => fields['name']?.isNotEmpty == true
      ? fields['name']!
      : fields[kind == EntryKind.email
                ? 'address'
                : kind == EntryKind.phone
                ? 'number'
                : 'bank'] ??
            '';
  String value(String key) => fields[key] ?? '';
  DateTime? get deadline {
    if (value('deadlineMode') != 'auto') return parseDate(value('deadline'));
    final last = parseDate(value('lastAction'));
    final days = int.tryParse(value('cycle'));
    return last != null && days != null && days > 0
        ? addCalendarDays(last, days)
        : null;
  }

  VaultEntry edit({
    Map<String, String>? fields,
    bool? deleted,
    String? imageId,
    bool removeImage = false,
    double? cropX,
    double? cropY,
    double? zoom,
    List<String>? links,
    List<String> mergeAncestors = const [],
  }) => VaultEntry(
    id: id,
    kind: kind,
    revision: uuid.v4(),
    updatedAt: DateTime.now().toUtc(),
    fields: fields ?? this.fields,
    ancestors: {...ancestors, revision, ...mergeAncestors}.toList(),
    links: links ?? this.links,
    deleted: deleted ?? this.deleted,
    imageId: removeImage ? null : imageId ?? this.imageId,
    cropX: cropX ?? this.cropX,
    cropY: cropY ?? this.cropY,
    zoom: zoom ?? this.zoom,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'revision': revision,
    'updatedAt': updatedAt.toIso8601String(),
    'fields': fields,
    'ancestors': ancestors,
    'links': links,
    'deleted': deleted,
    'imageId': imageId,
    'cropX': cropX,
    'cropY': cropY,
    'zoom': zoom,
  };
  factory VaultEntry.fromJson(Map<String, dynamic> j) {
    if (!Uuid.isValidUUID(fromString: j['id'] as String) ||
        !Uuid.isValidUUID(fromString: j['revision'] as String)) {
      throw const FormatException('无效条目标识');
    }
    final e = VaultEntry(
      id: j['id'],
      kind: EntryKind.values.byName(j['kind']),
      revision: j['revision'],
      updatedAt: DateTime.parse(j['updatedAt']),
      fields: Map<String, String>.from(j['fields']),
      ancestors: List<String>.from(j['ancestors']),
      links: List<String>.from(j['links']),
      deleted: j['deleted'] as bool,
      imageId: j['imageId'],
      cropX: (j['cropX'] as num).toDouble(),
      cropY: (j['cropY'] as num).toDouble(),
      zoom: (j['zoom'] as num).toDouble(),
    );
    if (e.kind == EntryKind.card && e.value('cardDesign').isNotEmpty) {
      CardDesign.decode(e.value('cardDesign'));
    }
    if (!e.cropX.isFinite ||
        e.cropX.abs() > 1 ||
        !e.cropY.isFinite ||
        e.cropY.abs() > 1 ||
        !e.zoom.isFinite ||
        e.zoom < 1 ||
        e.zoom > 3 ||
        e.ancestors.length > 10000 ||
        e.links.length > 10000 ||
        e.fields.values.any((v) => v.length > 20000)) {
      throw const FormatException('条目超出限制');
    }
    return e;
  }
}

class Vault {
  Vault({
    List<VaultEntry> entries = const [],
    Map<String, Uint8List> assets = const {},
    Map<EntryKind, List<String>> entryOrder = const {},
    List<CardPack> cardPacks = const [],
    this.display = const DisplayPreferences(),
    this.generation = 0,
    this.theme = 'system',
    List<int> reminderDays = const [30, 7, 1],
    this.reminderHour = 9,
    this.reminderMinute = 0,
  }) : entries = List.unmodifiable(entries),
       assets = Map.unmodifiable(assets),
       entryOrder = Map.unmodifiable(
         entryOrder.map(
           (kind, ids) => MapEntry(kind, List<String>.unmodifiable(ids)),
         ),
       ),
       cardPacks = List.unmodifiable(cardPacks),
       reminderDays = List.unmodifiable(reminderDays);
  final List<VaultEntry> entries;
  final Map<String, Uint8List> assets;
  final Map<EntryKind, List<String>> entryOrder;
  final List<CardPack> cardPacks;
  final DisplayPreferences display;
  final int generation, reminderHour, reminderMinute;
  final String theme;
  final List<int> reminderDays;
  Iterable<VaultEntry> get active => entries.where((e) => !e.deleted);

  List<VaultEntry> orderedEntries({EntryKind? kind, bool useManual = true}) {
    final result = active.where((e) => kind == null || kind == e.kind).toList();
    final deadlines = kind == EntryKind.phone
        ? {for (final e in result) e.id: e.deadline}
        : const <String, DateTime?>{};
    result.sort((a, b) {
      final aDue = deadlines[a.id], bDue = deadlines[b.id];
      if (aDue != null || bDue != null) {
        if (aDue == null) return 1;
        if (bDue == null) return -1;
        final byDeadline = aDue.compareTo(bDue);
        if (byDeadline != 0) return byDeadline;
      }
      if (a.kind == EntryKind.card && b.kind != EntryKind.card) return -1;
      if (b.kind == EntryKind.card && a.kind != EntryKind.card) return 1;
      final byRecency = b.updatedAt.compareTo(a.updatedAt);
      return byRecency == 0 ? a.id.compareTo(b.id) : byRecency;
    });
    if (!useManual) return result;
    // In All, keep each category's slots and apply its own manual order.
    for (final order in entryOrder.entries) {
      if (kind != null && kind != order.key) continue;
      final positions = <int>[];
      final remaining = <String, VaultEntry>{};
      for (var i = 0; i < result.length; i++) {
        final entry = result[i];
        if (entry.kind == order.key) {
          positions.add(i);
          remaining[entry.id] = entry;
        }
      }
      final ordered = [
        for (final id in order.value) ?remaining.remove(id),
        ...remaining.values,
      ];
      for (var i = 0; i < positions.length; i++) {
        result[positions[i]] = ordered[i];
      }
    }
    return result;
  }

  Vault copy({
    List<VaultEntry>? entries,
    Map<String, Uint8List>? assets,
    Map<EntryKind, List<String>>? entryOrder,
    List<CardPack>? cardPacks,
    DisplayPreferences? display,
    int? generation,
    String? theme,
    List<int>? reminderDays,
    int? reminderHour,
    int? reminderMinute,
  }) => Vault(
    entries: entries ?? this.entries,
    assets: assets ?? this.assets,
    entryOrder: entryOrder ?? this.entryOrder,
    cardPacks: cardPacks ?? this.cardPacks,
    display: display ?? this.display,
    generation: generation ?? this.generation,
    theme: theme ?? this.theme,
    reminderDays: reminderDays ?? this.reminderDays,
    reminderHour: reminderHour ?? this.reminderHour,
    reminderMinute: reminderMinute ?? this.reminderMinute,
  );
  Vault compact() {
    final ids = entries.where((e) => !e.deleted).map((e) => e.imageId).toSet();
    final cardIds = {
      for (final entry in active)
        if (entry.kind == EntryKind.card) entry.id,
    };
    return copy(
      assets: Map.fromEntries(assets.entries.where((a) => ids.contains(a.key))),
      entryOrder: {
        for (final kind in entryOrder.keys)
          kind: orderedEntries(kind: kind).map((entry) => entry.id).toList(),
      },
      cardPacks: [
        for (final pack in cardPacks)
          pack.withCards(pack.cards.where(cardIds.contains)),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'generation': generation,
    'entries': entries.map((e) => e.toJson()).toList(),
    'assets': assets.map((k, v) => MapEntry(k, base64Encode(v))),
    if (entryOrder.isNotEmpty)
      'entryOrder': entryOrder.map((kind, ids) => MapEntry(kind.name, ids)),
    'display': display.toJson(),
    if (cardPacks.isNotEmpty)
      'cardPacks': cardPacks.map((pack) => pack.toJson()).toList(),
    'theme': theme,
    'reminderDays': reminderDays,
    'reminderHour': reminderHour,
    'reminderMinute': reminderMinute,
  };
  factory Vault.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) throw const FormatException('不支持的保险库版本');
    final v = Vault(
      generation: j['generation'] as int,
      entries: (j['entries'] as List)
          .map((e) => VaultEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      assets: (j['assets'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, base64Decode(v as String)),
      ),
      entryOrder: (j['entryOrder'] as Map<String, dynamic>? ?? {}).map(
        (kind, ids) =>
            MapEntry(EntryKind.values.byName(kind), List<String>.from(ids)),
      ),
      display: DisplayPreferences.fromJson(
        j['display'] as Map<String, dynamic>? ?? {},
      ),
      cardPacks: [
        for (final p in j['cardPacks'] as List? ?? [])
          CardPack.fromJson(Map<String, dynamic>.from(p)),
      ],
      theme: j['theme'] as String,
      reminderDays: List<int>.from(j['reminderDays']),
      reminderHour: j['reminderHour'],
      reminderMinute: j['reminderMinute'],
    );
    v.validate();
    return v;
  }
  void validate() {
    final v = this;
    for (final entry in entries) {
      VaultEntry.fromJson(entry.toJson());
    }
    final entryIds = v.entries.map((e) => e.id).toSet();
    if (cardPacks.isNotEmpty) {
      final ids = <String>{}, members = <String>{};
      final activeCards = active
          .where((e) => e.kind == EntryKind.card)
          .map((e) => e.id)
          .toSet();
      if (cardPacks.length > 256) throw const FormatException('收纳包数量过多');
      for (final pack in cardPacks) {
        if (!Uuid.isValidUUID(fromString: pack.id) ||
            !ids.add(pack.id) ||
            pack.name.trim().isEmpty ||
            pack.name.runes.length > 40 ||
            pack.cards.any(
              (id) => !activeCards.contains(id) || !members.add(id),
            )) {
          throw const FormatException('无效的银行卡收纳包');
        }
      }
    }
    if (entryOrder.isNotEmpty) {
      final activeKinds = {for (final entry in active) entry.id: entry.kind};
      for (final order in entryOrder.entries) {
        if (order.value.toSet().length != order.value.length ||
            order.value.any((id) => activeKinds[id] != order.key)) {
          throw const FormatException('无效的条目顺序');
        }
      }
    }
    if (v.entries.length > 10000 ||
        v.entries.any((e) => e.links.any((id) => !entryIds.contains(id))) ||
        v.entries.map((e) => e.id).toSet().length != v.entries.length ||
        v.generation < 0 ||
        !['system', 'light', 'dark'].contains(v.theme) ||
        v.reminderDays.length > 16 ||
        v.reminderDays.any((d) => d < 0 || d > 3650) ||
        v.reminderHour < 0 ||
        v.reminderHour > 23 ||
        v.reminderMinute < 0 ||
        v.reminderMinute > 59 ||
        v.assets.values.any((b) => b.length > 12 * 1024 * 1024) ||
        v.active.any(
          (e) => e.imageId != null && !v.assets.containsKey(e.imageId),
        )) {
      throw const FormatException('保险库校验失败');
    }
  }
}
