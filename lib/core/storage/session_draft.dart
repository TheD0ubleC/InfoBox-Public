import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../security/crypto.dart';

abstract interface class SessionDraftFile {
  Future<Uint8List?> read(int maxBytes);
  Future<void> write(Uint8List bytes);
  Future<void> remove();
}

class DiskSessionDraftFile implements SessionDraftFile {
  DiskSessionDraftFile(this.file, {this.protectedWrite});
  final File file;
  final Future<void> Function(String, Uint8List)? protectedWrite;

  @override
  Future<Uint8List?> read(int maxBytes) async {
    if (!await file.exists()) return null;
    if (await file.length() > maxBytes) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> write(Uint8List bytes) async {
    final writeProtected = protectedWrite;
    if (writeProtected != null) {
      await writeProtected(file.path, bytes);
      return;
    }
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> remove() async {
    if (await file.exists()) await file.delete();
  }
}

/// One authenticated editor checkpoint, separate from the vault and backups.
class SessionDraftStore {
  SessionDraftStore(this.file, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final SessionDraftFile file;
  final DateTime Function() _now;
  static const _maxBytes = 20 * 1024 * 1024;
  static final _aad = utf8.encode('InfoBox.editor-checkpoint.v1');
  Future<void> _pending = Future<void>.value();
  int _version = 0;
  bool _discarded = false;

  Future<void> save(Map<String, dynamic> state, List<int> key) {
    final id = ++_version;
    _discarded = false;
    final savedAt = _now().millisecondsSinceEpoch;
    final keyCopy = Uint8List.fromList(key);
    return _pending = _pending.then((_) async {
      Uint8List? clear;
      try {
        if (id != _version) return;
        clear = utf8.encode(jsonEncode({'savedAt': savedAt, 'state': state}));
        if (clear.length > _maxBytes - 28) return;
        final sealed = await VaultCipher().encrypt(clear, keyCopy, aad: _aad);
        if (id == _version) await file.write(sealed);
      } catch (_) {
        // A failed checkpoint must not affect the live form or the vault.
      } finally {
        keyCopy.fillRange(0, keyCopy.length, 0);
        clear?.fillRange(0, clear.length, 0);
      }
    });
  }

  Future<void> clear() {
    ++_version;
    _discarded = true;
    return _pending = _pending.then((_) async {
      try {
        await file.remove();
      } catch (_) {
        // Never reopen a discarded draft in this session if deletion failed.
      }
    });
  }

  Future<Map<String, dynamic>?> read(List<int> key) async {
    await _pending;
    if (_discarded) return null;
    final id = _version;
    Uint8List? clear;
    try {
      final sealed = await file.read(_maxBytes);
      if (sealed == null || sealed.length > _maxBytes) return null;
      clear = await VaultCipher().decrypt(sealed, key, aad: _aad);
      if (id != _version) return null;
      final payload = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
      final age = _now().millisecondsSinceEpoch - (payload['savedAt'] as int);
      final state = payload['state'] as Map<String, dynamic>;
      if (age < 0 ||
          age >= const Duration(days: 1).inMilliseconds ||
          state['version'] != 1 ||
          state['pages'] is! List) {
        await this.clear();
        return null;
      }
      return state;
    } catch (_) {
      return null;
    } finally {
      clear?.fillRange(0, clear.length, 0);
    }
  }
}
