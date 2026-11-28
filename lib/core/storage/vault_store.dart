import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models.dart';
import '../security/crypto.dart';

abstract interface class VaultFiles {
  Future<Uint8List?> read(int slot);
  Future<void> write(int slot, Uint8List bytes);
}

class DiskVaultFiles implements VaultFiles {
  DiskVaultFiles(this.directory, {this.protectedWrite});
  final Directory directory;
  final Future<void> Function(String, Uint8List)? protectedWrite;
  File _file(int slot) => File('${directory.path}/vault.$slot.enc');
  @override
  Future<Uint8List?> read(int slot) async {
    final f = _file(slot);
    if (!await f.exists()) return null;
    if (await f.length() > 64 * 1024 * 1024) {
      throw const FormatException('保险库文件超出限制');
    }
    return f.readAsBytes();
  }

  @override
  Future<void> write(int slot, Uint8List bytes) async {
    await directory.create(recursive: true);
    if (protectedWrite != null) {
      await protectedWrite!(_file(slot).path, bytes);
    } else {
      await _file(slot).writeAsBytes(bytes, flush: true);
    }
  }
}

class VaultStore {
  VaultStore(this.files);
  final VaultFiles files;
  int _generation = 0;
  bool recovered = false;
  Future<Vault> load(List<int> key) async {
    final valid = <Vault>[];
    var present = 0;
    for (var i = 0; i < 2; i++) {
      final bytes = await files.read(i);
      if (bytes == null) continue;
      present++;
      Uint8List? clear;
      try {
        clear = await VaultCipher().decrypt(bytes, key, aad: localAad);
        valid.add(Vault.fromJson(jsonDecode(utf8.decode(clear))));
      } catch (_) {
        /* Try the other independently authenticated slot. */
      } finally {
        clear?.fillRange(0, clear.length, 0);
      }
    }
    if (valid.isEmpty && present > 0) {
      throw const FormatException('保险库损坏或设备密钥不可用；原文件已保留');
    }
    recovered = valid.length < present;
    valid.sort((a, b) => b.generation.compareTo(a.generation));
    final v = valid.isEmpty ? Vault() : valid.first;
    _generation = v.generation;
    return v;
  }

  Future<Vault> save(Vault vault, List<int> key) async {
    final next = vault.compact().copy(generation: _generation + 1);
    next.validate();
    final clear = utf8.encode(jsonEncode(next.toJson()));
    if (clear.length > 63 * 1024 * 1024) {
      throw const FormatException('保险库超过容量限制');
    }
    try {
      await files.write(
        next.generation % 2,
        await VaultCipher().encrypt(clear, key, aad: localAad),
      );
      _generation = next.generation;
      return next;
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  }
}
