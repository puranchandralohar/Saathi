import express from 'express';
import crypto from 'node:crypto';
import { db, now, localDate } from './db.js';
import { requireDevice, requireRole, requireLinkedSenior, newSecret, sha256 } from './auth.js';
import { consumeAiBudget, hourlyAllow } from './rateLimit.js';
import { askAi, scamCheckAi, aiAvailable, AiUnavailableError, LANGUAGES } from './ai.js';
import { runScamRules, rulesToResult } from './scamRules.js';
import { raiseAlert } from './alerts.js';
import { pushSyncToSenior } from './fcm.js';

export const router = express.Router();

// ---------- helpers ----------

const lang = (v) => (Object.hasOwn(LANGUAGES, v) ? v : 'en');
const str = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const bad = (res, error) => res.status(400).json({ error });
const isHHMM = (s) => typeof s === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(s);
const isDays = (s) => typeof s === 'string' && /^[1-7]{0,7}$/.test(s);
const isDate = (s) => typeof s === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s);

function validTimezone(tz) {
  if (typeof tz !== 'string' || !tz) return false;
  try {
    new Intl.DateTimeFormat('en', { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

function reminderOut(r) {
  return {
    id: r.id,
    title: r.title,
    kind: r.kind,
    time: r.time_hhmm,
    days: r.days,
    onceDate: r.once_date,
    active: !!r.active,
    deleted: !!r.deleted,
    updatedAt: r.updated_at,
    updatedBy: r.updated_by,
  };
}

/** Validates a reminder body. Returns [row, error]. */
function parseReminder(body, seniorId, updatedBy) {
  const id = str(body.id, 36);
  if (!/^[a-f0-9-]{36}$/.test(id)) return [null, 'bad_id'];
  const title = str(body.title, 80);
  if (!title && !body.deleted) return [null, 'bad_title'];
  if (!isHHMM(body.time)) return [null, 'bad_time'];
  const days = body.days ?? '1234567';
  if (!isDays(days)) return [null, 'bad_days'];
  const onceDate = body.onceDate ?? null;
  if (onceDate !== null && !isDate(onceDate)) return [null, 'bad_date'];
  const kind = ['medicine', 'routine', 'appointment'].includes(body.kind) ? body.kind : 'medicine';
  return [
    {
      id,
      senior_id: seniorId,
      title,
      kind,
      time_hhmm: body.time,
      days,
      once_date: onceDate,
      active: body.active === false ? 0 : 1,
      deleted: body.deleted ? 1 : 0,
      updated_at: Number.isFinite(body.updatedAt) ? Math.min(body.updatedAt, now()) : now(),
      updated_by: updatedBy,
    },
    null,
  ];
}

const upsertReminder = db.prepare(`
  INSERT INTO reminders (id, senior_id, title, kind, time_hhmm, days, once_date, active, deleted, updated_at, updated_by)
  VALUES (@id, @senior_id, @title, @kind, @time_hhmm, @days, @once_date, @active, @deleted, @updated_at, @updated_by)
  ON CONFLICT(id) DO UPDATE SET
    title = excluded.title, kind = excluded.kind, time_hhmm = excluded.time_hhmm, days = excluded.days,
    once_date = excluded.once_date, active = excluded.active, deleted = excluded.deleted,
    updated_at = excluded.updated_at, updated_by = excluded.updated_by
  WHERE excluded.updated_at > reminders.updated_at AND reminders.senior_id = excluded.senior_id
`);

// ---------- devices ----------

// Called once on first launch (after the app token middleware).
router.post('/devices/register', (req, res) => {
  if (!hourlyAllow(`register:${req.ip}`, 20)) return res.status(429).json({ error: 'too_many_requests' });
  const role = req.body.role === 'family' ? 'family' : req.body.role === 'senior' ? 'senior' : null;
  if (!role) return bad(res, 'bad_role');
  const id = crypto.randomUUID();
  const secret = newSecret();
  const tz = validTimezone(req.body.timezone) ? req.body.timezone : 'Asia/Kolkata';
  db.prepare(
    `INSERT INTO devices (id, secret_hash, role, name, language, timezone, created_at, last_seen_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
  ).run(id, sha256(secret), role, str(req.body.name, 40), lang(req.body.language), tz, now(), now());
  if (role === 'senior') {
    db.prepare('INSERT INTO consents (senior_id, updated_at) VALUES (?, ?)').run(id, now());
    db.prepare('INSERT INTO status (senior_id, last_active_at) VALUES (?, ?)').run(id, now());
  }
  res.json({ deviceId: id, deviceSecret: secret });
});

router.patch('/devices/me', requireDevice, (req, res) => {
  const d = req.device;
  const name = req.body.name !== undefined ? str(req.body.name, 40) : d.name;
  const language = req.body.language !== undefined ? lang(req.body.language) : d.language;
  const timezone = validTimezone(req.body.timezone) ? req.body.timezone : d.timezone;
  const fcm = req.body.fcmToken !== undefined ? str(req.body.fcmToken, 4096) || null : d.fcm_token;
  db.prepare('UPDATE devices SET name = ?, language = ?, timezone = ?, fcm_token = ? WHERE id = ?').run(
    name,
    language,
    timezone,
    fcm,
    d.id,
  );
  res.json({ ok: true });
});

// "Delete my data": removes the device and everything linked to it (cascades).
router.delete('/devices/me', requireDevice, (req, res) => {
  db.prepare('DELETE FROM devices WHERE id = ?').run(req.device.id);
  res.json({ ok: true });
});

// ---------- consent (senior) ----------

router.get('/consent', requireDevice, requireRole('senior'), (req, res) => {
  const c = db.prepare('SELECT * FROM consents WHERE senior_id = ?').get(req.device.id);
  res.json(consentOut(c));
});

router.put('/consent', requireDevice, requireRole('senior'), (req, res) => {
  const b = (k) => (req.body[k] ? 1 : 0);
  db.prepare(
    `INSERT INTO consents (senior_id, share_medicines, share_checkin, share_battery, share_sos_location, allow_family_edit, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(senior_id) DO UPDATE SET share_medicines = excluded.share_medicines, share_checkin = excluded.share_checkin,
       share_battery = excluded.share_battery, share_sos_location = excluded.share_sos_location,
       allow_family_edit = excluded.allow_family_edit, updated_at = excluded.updated_at`,
  ).run(req.device.id, b('medicines'), b('checkin'), b('battery'), b('sosLocation'), b('familyEdit'), now());
  res.json({ ok: true });
});

function consentOut(c = {}) {
  return {
    medicines: !!c.share_medicines,
    checkin: !!c.share_checkin,
    battery: !!c.share_battery,
    sosLocation: !!c.share_sos_location,
    familyEdit: !!c.allow_family_edit,
  };
}

// ---------- pairing ----------

router.post('/pairing/code', requireDevice, requireRole('senior'), (req, res) => {
  db.prepare('DELETE FROM pair_codes WHERE senior_id = ? OR expires_at < ?').run(req.device.id, now());
  let code;
  for (let i = 0; i < 10; i++) {
    code = String(crypto.randomInt(0, 1_000_000)).padStart(6, '0');
    if (!db.prepare('SELECT 1 FROM pair_codes WHERE code = ?').get(code)) break;
  }
  const expiresAt = now() + 15 * 60 * 1000;
  db.prepare('INSERT INTO pair_codes (code, senior_id, expires_at) VALUES (?, ?, ?)').run(code, req.device.id, expiresAt);
  res.json({ code, expiresAt });
});

router.post('/pairing/claim', requireDevice, requireRole('family'), (req, res) => {
  if (!hourlyAllow(`claim:${req.device.id}`, 10) || !hourlyAllow(`claimip:${req.ip}`, 30)) {
    return res.status(429).json({ error: 'too_many_attempts' });
  }
  const code = str(req.body.code, 6);
  const row = db.prepare('SELECT * FROM pair_codes WHERE code = ? AND expires_at > ?').get(code, now());
  if (!row) return res.status(404).json({ error: 'code_not_found' });
  db.prepare('INSERT OR IGNORE INTO links (senior_id, family_id, created_at) VALUES (?, ?, ?)').run(
    row.senior_id,
    req.device.id,
    now(),
  );
  db.prepare('DELETE FROM pair_codes WHERE code = ?').run(code);
  const senior = db.prepare('SELECT id, name FROM devices WHERE id = ?').get(row.senior_id);
  res.json({ seniorId: senior.id, seniorName: senior.name });
});

// Senior sees and removes linked family members.
router.get('/pairing/links', requireDevice, (req, res) => {
  const rows =
    req.device.role === 'senior'
      ? db
          .prepare(
            'SELECT d.id, d.name, l.created_at FROM links l JOIN devices d ON d.id = l.family_id WHERE l.senior_id = ?',
          )
          .all(req.device.id)
      : db
          .prepare(
            'SELECT d.id, d.name, l.created_at FROM links l JOIN devices d ON d.id = l.senior_id WHERE l.family_id = ?',
          )
          .all(req.device.id);
  res.json({ links: rows.map((r) => ({ id: r.id, name: r.name, linkedAt: r.created_at })) });
});

router.delete('/pairing/links/:otherId', requireDevice, (req, res) => {
  if (req.device.role === 'senior') {
    db.prepare('DELETE FROM links WHERE senior_id = ? AND family_id = ?').run(req.device.id, req.params.otherId);
  } else {
    db.prepare('DELETE FROM links WHERE senior_id = ? AND family_id = ?').run(req.params.otherId, req.device.id);
  }
  res.json({ ok: true });
});

// ---------- reminders sync (senior) ----------

router.get('/reminders', requireDevice, requireRole('senior'), (req, res) => {
  const since = Number(req.query.since) || 0;
  const rows = db
    .prepare('SELECT * FROM reminders WHERE senior_id = ? AND updated_at > ? ORDER BY updated_at')
    .all(req.device.id, since);
  res.json({ reminders: rows.map(reminderOut), serverTime: now() });
});

router.put('/reminders', requireDevice, requireRole('senior'), (req, res) => {
  const list = Array.isArray(req.body.reminders) ? req.body.reminders.slice(0, 200) : [];
  const tx = db.transaction(() => {
    for (const item of list) {
      const [row, err] = parseReminder(item, req.device.id, 'senior');
      if (!err) upsertReminder.run(row);
    }
  });
  tx();
  res.json({ ok: true, serverTime: now() });
});

// ---------- status, check-in, doses, SOS (senior) ----------

router.post('/status', requireDevice, requireRole('senior'), (req, res) => {
  const battery = Number.isInteger(req.body.battery) && req.body.battery >= 0 && req.body.battery <= 100 ? req.body.battery : null;
  db.prepare(
    `INSERT INTO status (senior_id, battery, charging, last_active_at, app_version) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(senior_id) DO UPDATE SET battery = COALESCE(excluded.battery, status.battery),
       charging = excluded.charging, last_active_at = excluded.last_active_at, app_version = excluded.app_version`,
  ).run(req.device.id, battery, req.body.charging ? 1 : 0, now(), str(req.body.appVersion, 20));
  res.json({ ok: true });
});

router.post('/checkin', requireDevice, requireRole('senior'), async (req, res) => {
  const mood = req.body.mood === 'not_good' ? 'not_good' : req.body.mood === 'good' ? 'good' : null;
  if (!mood) return bad(res, 'bad_mood');
  const day = localDate(now(), req.device.timezone);
  db.prepare(
    `INSERT INTO status (senior_id, checkin_date, checkin_mood, checkin_at, last_active_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(senior_id) DO UPDATE SET checkin_date = excluded.checkin_date, checkin_mood = excluded.checkin_mood,
       checkin_at = excluded.checkin_at, last_active_at = excluded.last_active_at`,
  ).run(req.device.id, day, mood, now(), now());
  const consent = db.prepare('SELECT * FROM consents WHERE senior_id = ?').get(req.device.id);
  let pushed = 0;
  if (mood === 'not_good' && consent?.share_checkin) pushed = await raiseAlert(req.device, 'not_good');
  res.json({ ok: true, familyNotified: pushed > 0 });
});

router.post('/doses', requireDevice, requireRole('senior'), async (req, res) => {
  const status = ['taken', 'missed', 'snoozed'].includes(req.body.status) ? req.body.status : null;
  const reminderId = str(req.body.reminderId, 36);
  const scheduledAt = Number(req.body.scheduledAt);
  if (!status || !reminderId || !Number.isFinite(scheduledAt)) return bad(res, 'bad_dose');
  const consent = db.prepare('SELECT * FROM consents WHERE senior_id = ?').get(req.device.id);
  if (!consent?.share_medicines) return res.json({ ok: true, stored: false });

  const existing = db
    .prepare('SELECT status FROM dose_events WHERE senior_id = ? AND reminder_id = ? AND scheduled_at = ?')
    .get(req.device.id, reminderId, scheduledAt);
  db.prepare(
    `INSERT INTO dose_events (senior_id, reminder_id, scheduled_at, status, at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(senior_id, reminder_id, scheduled_at) DO UPDATE SET status = excluded.status, at = excluded.at`,
  ).run(req.device.id, reminderId, scheduledAt, status, now());

  let pushed = 0;
  if (status === 'missed' && existing?.status !== 'missed') {
    const r = db.prepare('SELECT title FROM reminders WHERE id = ? AND senior_id = ?').get(reminderId, req.device.id);
    const time = new Intl.DateTimeFormat('en-IN', { timeZone: req.device.timezone, hour: 'numeric', minute: '2-digit' }).format(scheduledAt);
    pushed = await raiseAlert(req.device, 'missed_medicine', { detail: `${r?.title || str(req.body.title, 80) || 'medicine'} (${time})` });
  }
  res.json({ ok: true, stored: true, familyNotified: pushed > 0 });
});

router.post('/sos', requireDevice, requireRole('senior'), async (req, res) => {
  const consent = db.prepare('SELECT * FROM consents WHERE senior_id = ?').get(req.device.id);
  const lat = Number(req.body.lat);
  const lng = Number(req.body.lng);
  const withLocation = consent?.share_sos_location && Number.isFinite(lat) && Number.isFinite(lng);
  // SOS always notifies linked family (that is its purpose); location only if consented.
  const pushed = await raiseAlert(req.device, 'sos', withLocation ? { lat, lng } : {});
  res.json({ ok: true, familyNotified: pushed });
});

// ---------- family views ----------

router.get('/family/seniors', requireDevice, requireRole('family'), (req, res) => {
  const rows = db
    .prepare('SELECT d.id, d.name FROM links l JOIN devices d ON d.id = l.senior_id WHERE l.family_id = ?')
    .all(req.device.id);
  res.json({ seniors: rows });
});

router.get('/family/seniors/:seniorId/today', requireDevice, requireRole('family'), requireLinkedSenior, (req, res) => {
  const s = req.senior;
  const c = req.consent;
  const st = db.prepare('SELECT * FROM status WHERE senior_id = ?').get(s.id) || {};
  const today = localDate(now(), s.timezone);
  const out = {
    senior: { id: s.id, name: s.name, timezone: s.timezone },
    consent: consentOut(c),
    lastActiveAt: st.last_active_at || s.last_seen_at,
  };
  if (c.share_battery) out.battery = { level: st.battery, charging: !!st.charging };
  if (c.share_checkin) out.checkin = st.checkin_date === today ? { mood: st.checkin_mood, at: st.checkin_at } : null;
  if (c.share_medicines) {
    out.reminders = db
      .prepare('SELECT * FROM reminders WHERE senior_id = ? AND deleted = 0 ORDER BY time_hhmm')
      .all(s.id)
      .map(reminderOut);
    const dayStart = now() - 24 * 3600 * 1000;
    out.doses = db
      .prepare('SELECT reminder_id, scheduled_at, status, at FROM dose_events WHERE senior_id = ? AND scheduled_at > ? ORDER BY scheduled_at')
      .all(s.id, dayStart)
      .map((d) => ({ reminderId: d.reminder_id, scheduledAt: d.scheduled_at, status: d.status, at: d.at }));
  }
  out.alerts = db
    .prepare('SELECT type, payload, created_at FROM alerts WHERE senior_id = ? AND created_at > ? ORDER BY created_at DESC LIMIT 20')
    .all(s.id, now() - 3 * 24 * 3600 * 1000)
    .map((a) => ({ type: a.type, at: a.created_at, ...JSON.parse(a.payload) }));
  res.json(out);
});

function requireFamilyEdit(req, res, next) {
  if (!req.consent.allow_family_edit || !req.consent.share_medicines) {
    return res.status(403).json({ error: 'senior_has_not_allowed_editing' });
  }
  next();
}

router.put(
  '/family/seniors/:seniorId/reminders/:id',
  requireDevice,
  requireRole('family'),
  requireLinkedSenior,
  requireFamilyEdit,
  async (req, res) => {
    const existing = db.prepare('SELECT senior_id FROM reminders WHERE id = ?').get(req.params.id);
    if (existing && existing.senior_id !== req.senior.id) return res.status(404).json({ error: 'not_found' });
    const [row, err] = parseReminder({ ...req.body, id: req.params.id, updatedAt: now() }, req.senior.id, 'family');
    if (err) return bad(res, err);
    upsertReminder.run(row);
    await pushSyncToSenior(req.senior.id).catch(() => 0);
    res.json({ ok: true, reminder: reminderOut(row) });
  },
);

router.delete(
  '/family/seniors/:seniorId/reminders/:id',
  requireDevice,
  requireRole('family'),
  requireLinkedSenior,
  requireFamilyEdit,
  async (req, res) => {
    db.prepare("UPDATE reminders SET deleted = 1, updated_at = ?, updated_by = 'family' WHERE id = ? AND senior_id = ?").run(
      now(),
      req.params.id,
      req.senior.id,
    );
    await pushSyncToSenior(req.senior.id).catch(() => 0);
    res.json({ ok: true });
  },
);

// ---------- AI: assistant and scam checker ----------

const askCache = new Map(); // in-memory only: question hash -> answer (text-only questions)
const MAX_IMAGE_B64 = 1_600_000; // ~1.2 MB image

router.post('/ask', requireDevice, async (req, res) => {
  const question = str(req.body.question, 1000);
  const language = lang(req.body.language);
  let image;
  if (req.body.image) {
    const data = str(req.body.image.data, MAX_IMAGE_B64 + 1);
    const mediaType = ['image/jpeg', 'image/png', 'image/webp'].includes(req.body.image.mediaType) ? req.body.image.mediaType : null;
    if (!data || data.length > MAX_IMAGE_B64 || !mediaType || !/^[A-Za-z0-9+/=]+$/.test(data)) return bad(res, 'bad_image');
    image = { data, mediaType };
  }
  if (!question && !image) return bad(res, 'empty_question');
  if (!aiAvailable()) return res.status(503).json({ error: 'ai_unavailable' });

  const key = image ? null : sha256(`${language}|${question.toLowerCase().replace(/\s+/g, ' ')}`);
  if (key && askCache.has(key)) return res.json({ answer: askCache.get(key), cached: true });

  const limited = consumeAiBudget(req.device.id, req.ip, image ? 2 : 1);
  if (limited) return res.status(429).json({ error: 'daily_limit', limit: limited });

  try {
    const answer = await askAi({ question, lang: language, image });
    if (key) {
      if (askCache.size > 2000) askCache.clear();
      askCache.set(key, answer);
    }
    res.json({ answer });
  } catch (e) {
    console.error('[ask]', e.constructor?.name, e.status || '', e.message);
    res.status(e instanceof AiUnavailableError && e.message === 'refusal' ? 422 : 503).json({ error: 'ai_failed' });
  }
});

router.post('/scam-check', requireDevice, async (req, res) => {
  const text = str(req.body.text, 4000);
  const language = lang(req.body.language);
  if (!text) return bad(res, 'empty_text');

  const rules = runScamRules(text);
  if (rules.confident) return res.json(rulesToResult(rules));

  const hash = sha256(`${language}|${text.toLowerCase().replace(/\s+/g, ' ')}`);
  const cached = db.prepare('SELECT result FROM scam_cache WHERE hash = ?').get(hash);
  if (cached) return res.json({ ...JSON.parse(cached.result), source: 'cache' });

  if (!aiAvailable() || consumeAiBudget(req.device.id, req.ip, 1)) {
    return res.json(rulesToResult(rules));
  }
  try {
    const ai = await scamCheckAi({ text, lang: language, signals: rules.signals });
    // Never let AI downgrade a message that rules already flagged as suspicious to "safe".
    if (ai.verdict === 'safe' && rules.verdict === 'suspicious') return res.json(rulesToResult(rules));
    const result = { ...ai, signals: rules.signals, source: 'ai' };
    db.prepare('INSERT OR REPLACE INTO scam_cache (hash, result, created_at) VALUES (?, ?, ?)').run(
      hash,
      JSON.stringify(result),
      now(),
    );
    res.json(result);
  } catch (e) {
    console.error('[scam-check]', e.constructor?.name, e.status || '', e.message);
    res.json(rulesToResult(rules));
  }
});
