import 'dart:io';

import '../models.dart';
import '../security/platform_security.dart';

class ReminderRequest {
  ReminderRequest(this.id, this.date);
  final String id;
  final DateTime date;
  Map<String, dynamic> toJson() => {
    'id': id,
    'year': date.year,
    'month': date.month,
    'day': date.day,
    'hour': date.hour,
    'minute': date.minute,
  };
}

List<ReminderRequest> planReminders(Vault vault, DateTime now) {
  final requests = <ReminderRequest>[];
  for (final e in vault.active.where(
    (e) => e.kind == EntryKind.phone && e.value('reminders') != 'off',
  )) {
    final deadline = e.deadline;
    if (deadline == null) continue;
    for (final offset in vault.reminderDays.toSet()) {
      final day = addCalendarDays(deadline, -offset);
      final date = DateTime(
        day.year,
        day.month,
        day.day,
        vault.reminderHour,
        vault.reminderMinute,
      );
      if (date.isAfter(now)) {
        requests.add(ReminderRequest('${e.id}.$offset', date));
      }
    }
  }
  requests.sort((a, b) => a.date.compareTo(b.date));
  return requests;
}

abstract interface class ReminderService {
  Future<String> status();
  Future<String> requestPermission();
  Future<String> schedule(Vault vault);
}

class PlatformReminders implements ReminderService {
  Future<void> _tail = Future.value();
  @override
  Future<String> status() async {
    if (!Platform.isIOS) return '未启用';
    final s = await native.invokeMapMethod<String, dynamic>(
      'notificationStatus',
    );
    return '${s?['permission']} · ${s?['pending']} 条';
  }

  @override
  Future<String> requestPermission() async {
    if (Platform.isIOS) await native.invokeMethod('requestNotifications');
    return status();
  }

  @override
  Future<String> schedule(Vault vault) {
    final task = _tail.then((_) => _schedule(vault));
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return task;
  }

  Future<String> _schedule(Vault vault) async {
    final all = planReminders(vault, DateTime.now());
    if (!Platform.isIOS) return '未启用';
    await native.invokeMethod('schedule', {
      'requests': all.take(64).map((r) => r.toJson()).toList(),
    });
    return '${await status()}${all.length > 64 ? ' · ${all.length - 64} 条待安排' : ''}';
  }
}
