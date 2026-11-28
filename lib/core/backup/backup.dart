import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../models.dart';
import '../security/crypto.dart';

// Public, authenticated header. Fixed v1 KDF profile bounds hostile inputs.
class BackupCodec {
  static const maxBytes = 64 * 1024 * 1024;
  Future<Uint8List> _key(String password, List<int> salt) async =>
      Uint8List.fromList(
        await (await Argon2id(
              parallelism: 1,
              memory: 65536,
              iterations: 3,
              hashLength: 32,
            ).deriveKey(
              secretKey: SecretKey(utf8.encode(password)),
              nonce: salt,
            ))
            .extractBytes(),
      );
  Future<Uint8List> encode(Vault vault, String password) async {
    if (password.runes.length < 12) {
      throw const FormatException('备份口令至少需要 12 个字符');
    }
    final snapshot = vault.compact()..validate();
    final payload = utf8.encode(jsonEncode(snapshot.toJson()));
    if (payload.length > maxBytes - 1024) {
      throw const FormatException('保险库超过 64 MiB 导出上限');
    }
    final salt = randomBytes(16), nonce = randomBytes(12);
    final header = utf8.encode(
      jsonEncode({
        'format': 'InfoBox.itvault',
        'version': 1,
        'kdf': 'argon2id',
        'memoryKiB': 65536,
        'iterations': 3,
        'parallelism': 1,
        'salt': base64Encode(salt),
        'nonce': base64Encode(nonce),
        'cipher': 'AES-256-GCM',
      }),
    );
    final key = await _key(password, salt);
    try {
      final body = await VaultCipher().encrypt(
        payload,
        key,
        aad: header,
        nonce: nonce,
      );
      final length = ByteData(4)..setUint32(0, header.length);
      return Uint8List.fromList([
        ...utf8.encode('ITV1'),
        ...length.buffer.asUint8List(),
        ...header,
        ...body.sublist(12),
      ]);
    } finally {
      key.fillRange(0, key.length, 0);
      payload.fillRange(0, payload.length, 0);
    }
  }

  Future<Vault> decode(Uint8List bytes, String password) async {
    if (bytes.length < 40 ||
        bytes.length > maxBytes ||
        utf8.decode(bytes.sublist(0, 4), allowMalformed: true) != 'ITV1') {
      throw const FormatException('不是有效的 .itvault 文件');
    }
    final n = ByteData.sublistView(bytes, 4, 8).getUint32(0);
    if (n > 2048 || n < 2 || 8 + n + 16 > bytes.length) {
      throw const FormatException('文件头损坏');
    }
    final header = bytes.sublist(8, 8 + n);
    final h = jsonDecode(utf8.decode(header)) as Map;
    if (h['format'] != 'InfoBox.itvault' ||
        h['version'] != 1 ||
        h['kdf'] != 'argon2id' ||
        h['memoryKiB'] != 65536 ||
        h['iterations'] != 3 ||
        h['parallelism'] != 1 ||
        h['cipher'] != 'AES-256-GCM') {
      throw const FormatException('不支持的备份版本或加密参数');
    }
    final salt = base64Decode(h['salt'] as String);
    final nonce = base64Decode(h['nonce'] as String);
    if (salt.length != 16 || nonce.length != 12) {
      throw const FormatException('无效盐值或 nonce');
    }
    final key = await _key(password, salt);
    Uint8List? clear;
    try {
      clear = await VaultCipher().decrypt(
        [...nonce, ...bytes.sublist(8 + n)],
        key,
        aad: header,
      );
      return Vault.fromJson(jsonDecode(utf8.decode(clear)));
    } finally {
      key.fillRange(0, key.length, 0);
      clear?.fillRange(0, clear.length, 0);
    }
  }
}

enum MergeAction { add, update, unchanged, conflict }

class MergeRow {
  MergeRow(this.incoming, this.local, this.action);
  final VaultEntry incoming;
  final VaultEntry? local;
  final MergeAction action;
}

List<MergeRow> previewMerge(Vault local, Vault incoming) {
  final index = {for (final e in local.entries) e.id: e};
  return incoming.entries.map((e) {
    final old = index[e.id];
    final action = old == null
        ? MergeAction.add
        : old.revision == e.revision &&
              jsonEncode(old.toJson()) == jsonEncode(e.toJson())
        ? MergeAction.unchanged
        : e.ancestors.contains(old.revision)
        ? MergeAction.update
        : old.ancestors.contains(e.revision)
        ? MergeAction.unchanged
        : MergeAction.conflict;
    return MergeRow(e, old, action);
  }).toList();
}

Vault mergeVaults(Vault local, Vault incoming, Set<String> takeIncoming) {
  final entries = {for (final e in local.entries) e.id: e};
  for (final row in previewMerge(local, incoming)) {
    if (row.local != null && row.local!.kind != row.incoming.kind) {
      throw const FormatException('条目类型冲突');
    }
    if (row.action == MergeAction.add || row.action == MergeAction.update) {
      entries[row.incoming.id] = row.incoming;
    }
    if (row.action == MergeAction.conflict) {
      final chosen = takeIncoming.contains(row.incoming.id)
          ? row.incoming
          : row.local!;
      entries[chosen.id] = chosen.edit(
        mergeAncestors: [
          ...row.incoming.ancestors,
          row.incoming.revision,
          ...row.local!.ancestors,
          row.local!.revision,
        ],
      );
    }
  }
  final assets = {...local.assets};
  for (final asset in incoming.assets.entries) {
    if (assets.containsKey(asset.key) &&
        base64Encode(assets[asset.key]!) != base64Encode(asset.value)) {
      throw const FormatException('图片标识冲突');
    }
    assets[asset.key] = asset.value;
  }
  final packIds = local.cardPacks.map((pack) => pack.id).toSet();
  final assigned = local.cardPacks.expand((pack) => pack.cards).toSet();
  return local
      .copy(
        entries: entries.values.toList(),
        assets: assets,
        entryOrder: {...incoming.entryOrder, ...local.entryOrder},
        cardPacks: [
          ...local.cardPacks,
          for (final pack in incoming.cardPacks)
            if (!packIds.contains(pack.id))
              pack.withCards(pack.cards.where(assigned.add)),
        ],
      )
      .compact();
}
