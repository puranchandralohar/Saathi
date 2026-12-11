import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local SQLite database. Everything the senior needs offline lives here:
/// reminders, dose history, contacts, check-ins, and an outbox of server calls waiting for internet.
class AppDb {
  static Database? _db;

  static Future<Database> get() async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'saathi.db'),
      version: 1,
      onConfigure: (db) async {
        // WAL lets the background alarm isolate and the UI isolate use the DB at the same time.
        await db.rawQuery('PRAGMA journal_mode=WAL');
      },
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE reminders (
            id TEXT PRIMARY KEY,
            nid INTEGER NOT NULL UNIQUE,
            title TEXT NOT NULL,
            kind TEXT NOT NULL DEFAULT 'medicine',
            time TEXT NOT NULL,
            days TEXT NOT NULL DEFAULT '1234567',
            once_date TEXT,
            active INTEGER NOT NULL DEFAULT 1,
            deleted INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL,
            updated_by TEXT NOT NULL DEFAULT 'senior',
            dirty INTEGER NOT NULL DEFAULT 1
          )''');
        await db.execute('''
          CREATE TABLE dose_log (
            reminder_id TEXT NOT NULL,
            scheduled_at INTEGER NOT NULL,
            status TEXT NOT NULL,
            acted_at INTEGER NOT NULL,
            PRIMARY KEY (reminder_id, scheduled_at)
          )''');
        await db.execute('''
          CREATE TABLE contacts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            phone TEXT NOT NULL,
            photo_path TEXT,
            is_emergency INTEGER NOT NULL DEFAULT 1,
            sort INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE checkins (
            date TEXT PRIMARY KEY,
            mood TEXT NOT NULL,
            at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE outbox (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            body TEXT,
            created_at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE alarm_checks (
            id INTEGER PRIMARY KEY,
            reminder_id TEXT NOT NULL,
            scheduled_at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            text TEXT NOT NULL,
            at INTEGER NOT NULL
          )''');
      },
    );
    return _db!;
  }

  /// Local-only history (questions asked, scam checks, SOS). Kept to the last 100 items.
  static Future<void> addHistory(String kind, String text) async {
    final db = await get();
    await db.insert('history', {'kind': kind, 'text': text, 'at': DateTime.now().millisecondsSinceEpoch});
    await db.rawDelete('DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT 100)');
  }

  static Future<void> wipe() async {
    final db = await get();
    for (final t in ['reminders', 'dose_log', 'contacts', 'checkins', 'outbox', 'alarm_checks', 'history']) {
      await db.delete(t);
    }
  }
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
