import 'dart:typed_data';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/db.dart';
import '../../core/prefs.dart';
import '../../core/strings.dart';
import '../background.dart';
import 'reminder_model.dart';
import 'reminder_repo.dart';

final notifications = FlutterLocalNotificationsPlugin();

/// Notification ids:  nid * 10000 + (day % 200) * 10 + kind
///   kind 0 = main alarm, 1 = repeat after 10 min, 2 = repeat after 20 min, 5 = missed check (alarm manager)
/// Check-in ids: 2100000000 + day % 200.  Test alarm: 2099999999.
class Scheduler {
  static const alarmChannel = 'saathi_alarm_v1';
  static const generalChannel = 'saathi_general_v1';
  static const familyChannel = 'saathi_family_alerts';
  static const periodicJobId = 7777;
  static const testAlarmId = 2099999999;

  static int _day(DateTime t) => DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ 86400000;
  static int notifId(int nid, DateTime t, int kind) => nid * 10000 + (_day(t) % 200) * 10 + kind;
  static int checkinId(DateTime t) => 2100000000 + _day(t) % 200;

  static bool _tzReady = false;

  /// Sets up notification channels. [onTap] receives taps and button presses.
  static Future<void> init({DidReceiveNotificationResponseCallback? onTap}) async {
    if (!_tzReady) {
      tzdata.initializeTimeZones();
      _tzReady = true;
    }
    await notifications.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: onTap,
    );
    final android = notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(AndroidNotificationChannel(
      alarmChannel,
      tr('alarm_channel'),
      importance: Importance.max,
      sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
    ));
    await android?.createNotificationChannel(AndroidNotificationChannel(generalChannel, tr('app_name'), importance: Importance.high));
    await android?.createNotificationChannel(AndroidNotificationChannel(familyChannel, tr('family_push_channel'), importance: Importance.max));
  }

  static Future<bool> canExact() async {
    final android = notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.canScheduleExactNotifications() ?? true;
  }

  static AndroidNotificationDetails _alarmDetails() => AndroidNotificationDetails(
        alarmChannel,
        tr('alarm_channel'),
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: true,
        playSound: true,
        sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        // FLAG_INSISTENT: the sound keeps looping until the person reacts.
        additionalFlags: Int32List.fromList(<int>[4]),
        visibility: NotificationVisibility.public,
        autoCancel: false,
        // Stop ringing after 9 minutes; the next repeat takes over.
        timeoutAfter: 9 * 60 * 1000,
        actions: [
          AndroidNotificationAction('taken', tr('taken'), showsUserInterface: true, cancelNotification: true),
          AndroidNotificationAction('later', tr('later'), showsUserInterface: true, cancelNotification: true),
        ],
      );

  static Future<void> _schedule(int id, DateTime at, String title, String body, String payload, AndroidNotificationDetails details, bool exact, {bool alarmClock = false}) async {
    await notifications.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      notificationDetails: NotificationDetails(android: details),
      androidScheduleMode: !exact
          ? AndroidScheduleMode.inexactAllowWhileIdle
          : alarmClock
              ? AndroidScheduleMode.alarmClock
              : AndroidScheduleMode.exactAllowWhileIdle,
      payload: payload,
    );
  }

  static bool _running = false;
  static bool _again = false;

  /// Rebuilds every alarm for the next 48 hours from the local database.
  /// Called on app start, after any change, after boot (via the periodic job) and every 3 hours.
  static Future<void> rescheduleAll() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _rescheduleOnce();
      } while (_again);
    } finally {
      _running = false;
    }
  }

  static Future<void> _rescheduleOnce() async {
    final db = await AppDb.get();

    for (final p in await notifications.pendingNotificationRequests()) {
      if (p.id != testAlarmId) await notifications.cancel(id: p.id);
    }
    for (final c in await db.query('alarm_checks')) {
      await AndroidAlarmManager.cancel(c['id'] as int);
    }
    await db.delete('alarm_checks');

    if (prefs.getString('role') != 'senior') return;

    final exact = await canExact();
    final now = DateTime.now();
    final from = now.subtract(const Duration(minutes: 30));
    final to = now.add(const Duration(hours: 48));

    for (final r in await ReminderRepo.all()) {
      for (final t in r.occurrencesBetween(from, to)) {
        final status = await ReminderRepo.doseStatus(r.id, t);
        if (status == 'taken' || status == 'missed') continue;
        final title = tr('time_for', {'title': r.title});
        final body = formatTime(r.hour, r.minute);
        final payload = 'dose|${r.id}|${t.millisecondsSinceEpoch}';
        if (t.isAfter(now)) {
          await _schedule(notifId(r.nid, t, 0), t, title, body, payload, _alarmDetails(), exact, alarmClock: true);
        }
        for (final k in [1, 2]) {
          final at = t.add(Duration(minutes: 10 * k));
          if (at.isAfter(now)) await _schedule(notifId(r.nid, t, k), at, title, body, payload, _alarmDetails(), exact);
        }
        final check = t.add(const Duration(minutes: 30));
        if (check.isAfter(now)) {
          final id = notifId(r.nid, t, 5);
          await db.insert('alarm_checks', {'id': id, 'reminder_id': r.id, 'scheduled_at': t.millisecondsSinceEpoch});
          await AndroidAlarmManager.oneShotAt(check, id, missedDoseCheck, exact: exact, wakeup: true, allowWhileIdle: true, rescheduleOnReboot: true);
        }
      }
    }

    // Morning check-in for today and tomorrow, if not done.
    final hour = prefs.getInt('checkinHour') ?? 9;
    for (final d in [now, now.add(const Duration(days: 1))]) {
      final at = DateTime(d.year, d.month, d.day, hour);
      if (!at.isAfter(now)) continue;
      final done = await db.query('checkins', where: 'date = ?', whereArgs: [dateKey(at)]);
      if (done.isNotEmpty) continue;
      await _schedule(
        checkinId(at),
        at,
        tr('checkin_title'),
        tr('checkin_notif_body'),
        'checkin',
        AndroidNotificationDetails(generalChannel, tr('app_name'), importance: Importance.high, priority: Priority.high, fullScreenIntent: false),
        exact,
      );
    }
  }

  /// Stops the ringing for one occurrence (main + repeats) and its missed check.
  static Future<void> cancelOccurrence(Reminder r, DateTime t, {bool keepMissedCheck = false}) async {
    for (final k in [0, 1, 2]) {
      await notifications.cancel(id: notifId(r.nid, t, k));
    }
    if (!keepMissedCheck) {
      final id = notifId(r.nid, t, 5);
      await AndroidAlarmManager.cancel(id);
      final db = await AppDb.get();
      await db.delete('alarm_checks', where: 'id = ?', whereArgs: [id]);
    }
  }

  /// Dismisses only what is on screen now, so the next repeat still rings in up to 10 minutes.
  static Future<void> dismissShown(Reminder r, DateTime t) async {
    final active = await notifications.getActiveNotifications();
    for (final n in active) {
      if (n.id != null && n.id! ~/ 10 == notifId(r.nid, t, 0) ~/ 10) await notifications.cancel(id: n.id!);
    }
  }

  static Future<void> scheduleTestAlarm() async {
    final at = DateTime.now().add(const Duration(minutes: 1));
    await _schedule(testAlarmId, at, tr('test_alarm_title'), tr('test_alarm_title'), 'test', _alarmDetails(), await canExact(), alarmClock: true);
  }

  static Future<void> startPeriodicJob() async {
    await AndroidAlarmManager.periodic(const Duration(hours: 3), periodicJobId, periodicRefresh,
        rescheduleOnReboot: true, allowWhileIdle: true, wakeup: false);
  }

  static Future<void> showNow(int id, String title, String body, {String channel = generalChannel, String? payload}) async {
    await notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(channel, channel == familyChannel ? tr('family_push_channel') : tr('app_name'),
            importance: Importance.max, priority: Priority.high, styleInformation: BigTextStyleInformation(body)),
      ),
      payload: payload,
    );
  }
}
