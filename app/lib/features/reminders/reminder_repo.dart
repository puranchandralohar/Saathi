import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/api.dart';
import '../../core/db.dart';
import '../../core/prefs.dart';
import 'reminder_model.dart';

class ReminderRepo {
  static Future<List<Reminder>> all() async {
    final db = await AppDb.get();
    final rows = await db.query('reminders', where: 'deleted = 0', orderBy: 'time');
    return rows.map(Reminder.fromRow).toList();
  }

  static Future<Reminder?> byId(String id) async {
    final db = await AppDb.get();
    final rows = await db.query('reminders', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Reminder.fromRow(rows.first);
  }

  static Future<int> _nextNid(Database db) async {
    final r = await db.rawQuery('SELECT COALESCE(MAX(nid), 0) + 1 AS n FROM reminders');
    return ((r.first['n'] as int) % 200000) + 1;
  }

  static Reminder newReminder({required String title, required String kind, required String time, String days = '1234567', String? onceDate}) => Reminder(
        id: const Uuid().v4(),
        nid: 0,
        title: title,
        kind: kind,
        time: time,
        days: days,
        onceDate: onceDate,
        active: true,
        deleted: false,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        updatedBy: 'senior',
      );

  /// Saves a reminder edited on this phone and marks it to be sent to the server.
  static Future<Reminder> save(Reminder r) async {
    final db = await AppDb.get();
    final existing = await byId(r.id);
    final nid = existing?.nid ?? await _nextNid(db);
    final saved = r.copyWith(nid: nid, updatedAt: DateTime.now().millisecondsSinceEpoch, updatedBy: 'senior');
    await db.insert('reminders', saved.toRow(dirty: true), conflictAlgorithm: ConflictAlgorithm.replace);
    return saved;
  }

  static Future<void> delete(String id) async {
    final db = await AppDb.get();
    await db.update('reminders', {'deleted': 1, 'dirty': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [id]);
  }

  // ---------- doses ----------

  static Future<String?> doseStatus(String reminderId, DateTime at) async {
    final db = await AppDb.get();
    final rows = await db.query('dose_log',
        columns: ['status'], where: 'reminder_id = ? AND scheduled_at = ?', whereArgs: [reminderId, at.millisecondsSinceEpoch]);
    return rows.isEmpty ? null : rows.first['status'] as String;
  }

  static Future<Map<String, Object?>?> doseRow(String reminderId, DateTime at) async {
    final db = await AppDb.get();
    final rows = await db.query('dose_log', where: 'reminder_id = ? AND scheduled_at = ?', whereArgs: [reminderId, at.millisecondsSinceEpoch]);
    return rows.isEmpty ? null : rows.first;
  }

  /// Records taken / snoozed / missed locally and tells the server (queued if offline).
  static Future<void> setDose(String reminderId, DateTime at, String status, {String? title}) async {
    final db = await AppDb.get();
    await db.insert(
      'dose_log',
      {'reminder_id': reminderId, 'scheduled_at': at.millisecondsSinceEpoch, 'status': status, 'acted_at': DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (prefs.getString('role') == 'senior') {
      await Api.enqueue('POST', '/doses', {
        'reminderId': reminderId,
        'scheduledAt': at.millisecondsSinceEpoch,
        'status': status,
        'title': ?title,
      });
    }
  }

  /// Today's occurrences with their status, for the home card and the reminders list.
  static Future<List<({Reminder reminder, DateTime at, String? status})>> today() async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1)).subtract(const Duration(seconds: 1));
    final out = <({Reminder reminder, DateTime at, String? status})>[];
    for (final r in await all()) {
      for (final t in r.occurrencesBetween(start, end)) {
        out.add((reminder: r, at: t, status: await doseStatus(r.id, t)));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// The next reminder that has not been done yet (including one that is ringing now).
  static Future<({Reminder reminder, DateTime at})?> next() async {
    final now = DateTime.now();
    ({Reminder reminder, DateTime at})? best;
    for (final r in await all()) {
      for (final t in r.occurrencesBetween(now.subtract(const Duration(minutes: 30)), now.add(const Duration(days: 2)))) {
        final st = await doseStatus(r.id, t);
        if (st == 'taken' || st == 'missed') continue;
        if (best == null || t.isBefore(best.at)) best = (reminder: r, at: t);
        break;
      }
    }
    return best;
  }

  // ---------- sync with server (senior) ----------

  static bool _syncing = false;

  /// Sends local changes, then pulls changes made by family. Returns true if anything changed locally.
  static Future<bool> sync() async {
    if (_syncing || prefs.getString('role') != 'senior') return false;
    _syncing = true;
    var changed = false;
    try {
      final db = await AppDb.get();
      final dirty = await db.query('reminders', where: 'dirty = 1');
      if (dirty.isNotEmpty) {
        await Api.call('PUT', '/reminders', body: {'reminders': dirty.map((r) => Reminder.fromRow(r).toJson()).toList()});
        for (final r in dirty) {
          await db.update('reminders', {'dirty': 0}, where: 'id = ? AND updated_at = ?', whereArgs: [r['id'], r['updated_at']]);
        }
      }
      final since = prefs.getInt('lastSyncServerTime') ?? 0;
      final res = await Api.call('GET', '/reminders?since=$since');
      for (final j in (res['reminders'] as List).cast<Map<String, dynamic>>()) {
        final remote = Reminder.fromJson(j);
        final local = await byId(remote.id);
        if (local != null && local.updatedAt >= remote.updatedAt) continue;
        final nid = local?.nid ?? await _nextNid(db);
        await db.insert('reminders', remote.copyWith(nid: nid).toRow(dirty: false), conflictAlgorithm: ConflictAlgorithm.replace);
        changed = true;
      }
      await prefs.setInt('lastSyncServerTime', (res['serverTime'] as num).toInt());
    } catch (_) {
      // Offline or server asleep: local reminders keep working.
    } finally {
      _syncing = false;
    }
    return changed;
  }
}
