import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/models.dart';
import '../core/security/platform_security.dart';
import '../core/security/access_settings.dart';
import '../core/security/crypto.dart';
import '../core/storage/vault_store.dart';
import '../core/storage/session_draft.dart';
import '../core/notifications/reminders.dart';

class VaultController extends ChangeNotifier {
  VaultController(
    this.store,
    this.security,
    this.reminders, {
    this.access,
    this.drafts,
  });
  final VaultStore store;
  final DeviceSecurity security;
  final ReminderService reminders;
  final AccessSettings? access;
  final SessionDraftStore? drafts;
  DeviceAuthInfo authInfo = const DeviceAuthInfo();
  Future<void>? _initializing;
  bool _accessReady = false;
  bool get accessReady => access == null || _accessReady;
  bool get automaticUnlock => access?.automatic ?? true;
  int get lockAfterSeconds => access?.lockAfterSeconds ?? 0;
  Future<void> initializeAccess() => _initializing ??= _initializeAccess();
  Future<void> _initializeAccess() async {
    try {
      await access?.initialize();
      _accessReady = true;
      try {
        authInfo = await security.authenticationInfo();
      } catch (_) {
        authInfo = const DeviceAuthInfo();
      }
    } catch (_) {
      error = '无法读取解锁设置，请重新打开应用';
    }
    notifyListeners();
  }

  Vault? vault;
  Uint8List? _key;
  bool busy = false, authenticating = false;
  int epoch = 0;
  String? error;
  String notificationStatus = '尚未检查';
  Future<Uint8List?>? _sealedResume;
  Map<String, dynamic>? _resumedState;
  int _resumeGeneration = 0;
  static final _resumeAad = utf8.encode('InfoBox.session-resume.v1');
  Map<String, dynamic>? takeResumedState() {
    final value = _resumedState;
    _resumedState = null;
    return value;
  }

  void checkpointEditor(Map<String, dynamic> state) {
    final key = _key;
    if (unlocked && key != null) drafts?.save(state, key);
  }

  Future<void> clearEditorCheckpoint() async {
    await drafts?.clear();
  }

  void lockForBackground(Map<String, dynamic> state) {
    if (!unlocked || _key == null) {
      _lock(clearResume: false);
      return;
    }
    try {
      // Authentication may finish before Flutter renders the restored routes.
      // Keep that pending snapshot instead of replacing it with an empty stack.
      state = _resumedState ?? state;
      final generation = ++_resumeGeneration;
      final clear = utf8.encode(jsonEncode(state));
      if (clear.length > 72 * 1024 * 1024) {
        clear.fillRange(0, clear.length, 0);
        lock();
        return;
      }
      final key = Uint8List.fromList(_key!);
      _resumedState = null;
      _sealedResume = (() async {
        try {
          final sealed = await VaultCipher().encrypt(
            clear,
            key,
            aad: _resumeAad,
          );
          if (_resumeGeneration != generation) {
            sealed.fillRange(0, sealed.length, 0);
            return null;
          }
          return sealed;
        } catch (_) {
          return null;
        } finally {
          clear.fillRange(0, clear.length, 0);
          key.fillRange(0, key.length, 0);
        }
      })();
    } catch (_) {
      lock();
      return;
    }
    _lock(clearResume: false);
  }

  bool get unlocked => vault != null;
  Future<void> unlock() async {
    if (busy || unlocked) return;
    busy = true;
    authenticating = true;
    error = null;
    notifyListeners();
    final ticket = epoch;
    Uint8List? key;
    try {
      await initializeAccess();
      if (!accessReady) throw StateError('无法读取解锁设置');
      if (ticket != epoch) return;
      key = await security.unlockKey();
      if (ticket != epoch) return;
      final loaded = await store.load(key);
      if (ticket != epoch) return;
      await access?.afterSystemUnlock();
      if (ticket != epoch) return;
      final resume = await _sealedResume;
      if (ticket != epoch) return;
      Map<String, dynamic>? resumedState;
      if (resume != null) {
        Uint8List? clear;
        try {
          clear = await VaultCipher().decrypt(resume, key, aad: _resumeAad);
          if (ticket != epoch) return;
          final state = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
          if (state['version'] == 1) resumedState = state;
        } catch (_) {
          resumedState = null;
        } finally {
          clear?.fillRange(0, clear.length, 0);
        }
      }
      await _schedule(loaded);
      if (ticket != epoch) return;
      resumedState ??= await drafts?.read(key);
      if (ticket != epoch) return;
      // Publish the key, vault and navigation snapshot together. In particular,
      // notification callbacks must not leave a half-open foreground session.
      _resumedState = resumedState;
      _sealedResume = null;
      resume?.fillRange(0, resume.length, 0);
      _key = key;
      key = null;
      vault = loaded;
      if (store.recovered) error = '检测到未完成的写入，已恢复上一个有效快照。';
    } catch (_) {
      if (ticket == epoch) error = accessReady ? '未能解锁，请重试' : '无法读取解锁设置';
    } finally {
      key?.fillRange(0, key.length, 0);
      busy = false;
      authenticating = false;
      notifyListeners();
    }
  }

  void lock() => _lock(clearResume: true);
  void _lock({required bool clearResume}) {
    if (clearResume) {
      clearEditorCheckpoint();
      _resumeGeneration++;
      _resumedState = null;
      _sealedResume?.then((v) => v?.fillRange(0, v.length, 0));
      _sealedResume = null;
    }
    epoch++;
    _key?.fillRange(0, _key!.length, 0);
    _key = null;
    vault = null;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    security.clearClipboard().catchError((_) {});
    security.cancelAuthentication().catchError((_) {});
    notifyListeners();
  }

  Future<bool> verify() async {
    if (!unlocked || busy || authenticating) return false;
    final ticket = epoch;
    authenticating = true;
    notifyListeners();
    try {
      return await security.authenticate() && ticket == epoch && unlocked;
    } catch (_) {
      return false;
    } finally {
      authenticating = false;
      notifyListeners();
    }
  }

  Future<void> setAutomaticUnlock(bool value) async {
    if (!unlocked || access == null || busy || authenticating) {
      throw StateError('保险库已锁定');
    }
    busy = true;
    notifyListeners();
    try {
      await access!.setAutomatic(value);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> setLockDelay(int seconds) async {
    if (!unlocked || access == null || busy || authenticating) {
      throw StateError('保险库已锁定');
    }
    busy = true;
    notifyListeners();
    try {
      await access!.setLockDelay(seconds);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> commit(Vault next, {bool updateReminders = true}) async {
    if (busy || _key == null) throw StateError('保险库已锁定或正在保存');
    final ticket = epoch;
    final key = Uint8List.fromList(_key!);
    busy = true;
    notifyListeners();
    try {
      final saved = await store.save(next, key);
      if (epoch == ticket) {
        vault = saved;
        if (updateReminders) await reschedule();
      }
    } finally {
      key.fillRange(0, key.length, 0);
      busy = false;
      notifyListeners();
    }
  }

  Future<void> setEntryOrder(EntryKind kind, List<String>? ids) async {
    final current = vault;
    if (current == null) throw StateError('保险库已锁定');
    final order = {...current.entryOrder};
    if (ids == null) {
      order.remove(kind);
    } else {
      final available = {
        for (final e in current.active)
          if (e.kind == kind) e.id,
      };
      if (ids.length != available.length ||
          ids.toSet().length != ids.length ||
          !available.containsAll(ids)) {
        throw StateError('条目已变更，请重新调整顺序');
      }
      order[kind] = ids;
    }
    await commit(current.copy(entryOrder: order), updateReminders: false);
  }

  Future<void> saveEntry(
    VaultEntry entry, {
    Uint8List? image,
    bool updateReminders = true,
  }) async {
    final current = vault!;
    final assets = {...current.assets};
    if (image != null && entry.imageId != null) assets[entry.imageId!] = image;
    await commit(
      current.copy(
        entries: [...current.entries.where((e) => e.id != entry.id), entry],
        assets: assets,
      ),
      updateReminders: updateReminders,
    );
  }

  Future<void> completePhone(VaultEntry e) async {
    final fields = {...e.fields, 'lastAction': dateText(DateTime.now())};
    final cycle = int.tryParse(e.value('cycle'));
    if (cycle != null && cycle > 0) {
      fields['deadlineMode'] = 'auto';
    } else {
      fields['deadline'] = '';
      fields['deadlineMode'] = 'manual';
    }
    await saveEntry(e.edit(fields: fields));
  }

  Future<void> reschedule() async {
    final current = vault;
    if (current != null) await _schedule(current);
  }

  Future<void> _schedule(Vault current) async {
    try {
      notificationStatus = await reminders.schedule(current);
    } catch (_) {
      notificationStatus = '排程失败，请在设置中重试';
    }
  }
}
