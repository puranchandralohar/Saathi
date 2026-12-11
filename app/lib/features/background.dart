import 'dart:ui';

import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/db.dart';
import '../core/prefs.dart';
import '../core/strings.dart';
import 'reminders/reminder_repo.dart';
import 'reminders/scheduler.dart';

/// Code here runs in background isolates (alarm manager, push messages) where the UI is not running.

Future<void> backgroundInit() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await initPrefs();
  await initializeDateFormatting();
  await Scheduler.init();
}

/// Fires 30 minutes after a reminder. If it was not marked done, records it as missed
/// and tells family (only if the senior agreed to share medicines).
@pragma('vm:entry-point')
Future<void> missedDoseCheck(int alarmId) async {
  await backgroundInit();
  final db = await AppDb.get();
  final rows = await db.query('alarm_checks', where: 'id = ?', whereArgs: [alarmId]);
  if (rows.isEmpty) return;
  final reminderId = rows.first['reminder_id'] as String;
  final at = DateTime.fromMillisecondsSinceEpoch(rows.first['scheduled_at'] as int);
  await db.delete('alarm_checks', where: 'id = ?', whereArgs: [alarmId]);

  final status = await ReminderRepo.doseStatus(reminderId, at);
  if (status == 'taken' || status == 'missed') return;
  final r = await ReminderRepo.byId(reminderId);
  if (r == null || r.deleted) return;

  await ReminderRepo.setDose(reminderId, at, 'missed', title: r.title);
  await Scheduler.cancelOccurrence(r, at, keepMissedCheck: true);
  await Scheduler.showNow(alarmId, tr('missed_title'), tr('missed_body', {'title': r.title}), payload: 'reminders');
  await Api.flushOutbox();
}

/// Every 3 hours (and after a reboot): re-sync and rebuild alarms, send a status heartbeat.
@pragma('vm:entry-point')
Future<void> periodicRefresh() async {
  await backgroundInit();
  await Api.flushOutbox();
  await ReminderRepo.sync();
  await Scheduler.rescheduleAll();
  await sendStatus(force: true);
}

/// Push messages that arrive while the app is closed.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await backgroundInit();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  if (message.data['type'] == 'sync_reminders') {
    await ReminderRepo.sync();
    await Scheduler.rescheduleAll();
  }
}

/// Battery and "last active" for family (server keeps it only if the senior consented).
Future<void> sendStatus({bool force = false}) async {
  if (prefs.getString('role') != 'senior' || !Api.isRegistered && !force) return;
  final last = prefs.getInt('lastStatusAt') ?? 0;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (!force && now - last < 15 * 60 * 1000) return;
  try {
    final battery = Battery();
    final level = await battery.batteryLevel;
    final state = await battery.batteryState;
    await Api.call('POST', '/status', body: {
      'battery': level,
      'charging': state == BatteryState.charging || state == BatteryState.full,
      'appVersion': AppConfig.appVersion,
    });
    await prefs.setInt('lastStatusAt', now);
  } catch (_) {}
}
