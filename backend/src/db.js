import Database from 'better-sqlite3';
import fs from 'node:fs';
import path from 'node:path';

const dbPath = process.env.DB_PATH || './data/saathi.db';
fs.mkdirSync(path.dirname(path.resolve(dbPath)), { recursive: true });

export const db = new Database(dbPath);
db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');

db.exec(`
CREATE TABLE IF NOT EXISTS devices (
  id            TEXT PRIMARY KEY,
  secret_hash   TEXT NOT NULL,
  role          TEXT NOT NULL CHECK (role IN ('senior','family')),
  name          TEXT NOT NULL DEFAULT '',
  language      TEXT NOT NULL DEFAULT 'en',
  timezone      TEXT NOT NULL DEFAULT 'Asia/Kolkata',
  fcm_token     TEXT,
  created_at    INTEGER NOT NULL,
  last_seen_at  INTEGER NOT NULL
);

-- What the senior agreed to share with linked family members.
CREATE TABLE IF NOT EXISTS consents (
  senior_id         TEXT PRIMARY KEY REFERENCES devices(id) ON DELETE CASCADE,
  share_medicines   INTEGER NOT NULL DEFAULT 0,
  share_checkin     INTEGER NOT NULL DEFAULT 0,
  share_battery     INTEGER NOT NULL DEFAULT 0,
  share_sos_location INTEGER NOT NULL DEFAULT 0,
  allow_family_edit INTEGER NOT NULL DEFAULT 0,
  updated_at        INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS pair_codes (
  code        TEXT PRIMARY KEY,
  senior_id   TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  expires_at  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS links (
  senior_id   TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  family_id   TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  created_at  INTEGER NOT NULL,
  PRIMARY KEY (senior_id, family_id)
);

-- Copy of the senior's reminders so family can view/edit them. Last-write-wins on updated_at.
CREATE TABLE IF NOT EXISTS reminders (
  id          TEXT PRIMARY KEY,
  senior_id   TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  title       TEXT NOT NULL,
  kind        TEXT NOT NULL DEFAULT 'medicine',
  time_hhmm   TEXT NOT NULL,
  days        TEXT NOT NULL DEFAULT '1234567',
  once_date   TEXT,
  active      INTEGER NOT NULL DEFAULT 1,
  deleted     INTEGER NOT NULL DEFAULT 0,
  updated_at  INTEGER NOT NULL,
  updated_by  TEXT NOT NULL DEFAULT 'senior'
);
CREATE INDEX IF NOT EXISTS idx_reminders_senior ON reminders(senior_id, updated_at);

-- Only status (taken/missed/snoozed), never free text.
CREATE TABLE IF NOT EXISTS dose_events (
  senior_id     TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  reminder_id   TEXT NOT NULL,
  scheduled_at  INTEGER NOT NULL,
  status        TEXT NOT NULL CHECK (status IN ('taken','missed','snoozed')),
  at            INTEGER NOT NULL,
  PRIMARY KEY (senior_id, reminder_id, scheduled_at)
);

CREATE TABLE IF NOT EXISTS status (
  senior_id       TEXT PRIMARY KEY REFERENCES devices(id) ON DELETE CASCADE,
  battery         INTEGER,
  charging        INTEGER,
  last_active_at  INTEGER,
  checkin_date    TEXT,
  checkin_mood    TEXT,
  checkin_at      INTEGER,
  app_version     TEXT
);

CREATE TABLE IF NOT EXISTS alerts (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  senior_id   TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  type        TEXT NOT NULL,
  day         TEXT NOT NULL,
  payload     TEXT NOT NULL DEFAULT '{}',
  created_at  INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_alerts_senior ON alerts(senior_id, created_at);

-- Daily counters for rate limiting.
CREATE TABLE IF NOT EXISTS usage (
  key    TEXT NOT NULL,
  day    TEXT NOT NULL,
  count  INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (key, day)
);

-- Scam verdict cache keyed by a SHA-256 hash of the normalised message. The message itself is never stored.
CREATE TABLE IF NOT EXISTS scam_cache (
  hash        TEXT PRIMARY KEY,
  result      TEXT NOT NULL,
  created_at  INTEGER NOT NULL
);
`);

export function now() {
  return Date.now();
}

/** YYYY-MM-DD in the given IANA timezone. */
export function localDate(ts, timeZone = 'Asia/Kolkata') {
  return new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(ts);
}

/** Hour 0-23 in the given IANA timezone. */
export function localHour(ts, timeZone = 'Asia/Kolkata') {
  const h = new Intl.DateTimeFormat('en-GB', { timeZone, hour: '2-digit', hour12: false }).format(ts);
  return Number(h) % 24;
}

/** Remove old cache rows and stale counters. Called periodically. */
export function housekeeping() {
  const weekAgo = now() - 7 * 24 * 3600 * 1000;
  db.prepare('DELETE FROM scam_cache WHERE created_at < ?').run(weekAgo);
  db.prepare('DELETE FROM pair_codes WHERE expires_at < ?').run(now());
  const cutoff = localDate(now() - 3 * 24 * 3600 * 1000, 'UTC');
  db.prepare('DELETE FROM usage WHERE day < ?').run(cutoff);
  const ninetyDaysAgo = now() - 90 * 24 * 3600 * 1000;
  db.prepare('DELETE FROM dose_events WHERE at < ?').run(ninetyDaysAgo);
  db.prepare('DELETE FROM alerts WHERE created_at < ?').run(ninetyDaysAgo);
}
