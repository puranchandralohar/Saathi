import { db, localDate, now } from './db.js';

const today = () => localDate(now(), 'UTC');

const getCount = db.prepare('SELECT count FROM usage WHERE key = ? AND day = ?');
const bump = db.prepare(`
  INSERT INTO usage (key, day, count) VALUES (?, ?, ?)
  ON CONFLICT(key, day) DO UPDATE SET count = count + excluded.count
`);

function limits() {
  return {
    device: Number(process.env.LIMIT_DEVICE_DAILY_AI || 40),
    ip: Number(process.env.LIMIT_IP_DAILY_AI || 150),
    global: Number(process.env.LIMIT_GLOBAL_DAILY_AI || 3000),
  };
}

/**
 * Checks the per-device, per-IP and global daily AI budgets and, if all pass, consumes `cost` units.
 * Returns null when allowed, or the name of the limit that was hit.
 */
export const consumeAiBudget = db.transaction((deviceId, ip, cost = 1) => {
  const day = today();
  const l = limits();
  const keys = [
    ['device', `ai:dev:${deviceId}`, l.device],
    ['ip', `ai:ip:${ip}`, l.ip],
    ['global', 'ai:global', l.global],
  ];
  for (const [name, key, max] of keys) {
    const used = getCount.get(key, day)?.count || 0;
    if (used + cost > max) return name;
  }
  for (const [, key] of keys) bump.run(key, day, cost);
  return null;
});

/** Generic hourly counter, e.g. for pairing-code guesses. Returns true when allowed. */
export const hourlyAllow = db.transaction((key, max) => {
  const hourKey = new Date().toISOString().slice(0, 13); // YYYY-MM-DDTHH
  const used = getCount.get(key, hourKey)?.count || 0;
  if (used >= max) return false;
  bump.run(key, hourKey, 1);
  return true;
});

/** Simple in-memory per-IP burst limiter for all routes (120 requests / minute). */
const buckets = new Map();
export function burstLimiter(req, res, next) {
  const ip = req.ip || 'unknown';
  const minute = Math.floor(Date.now() / 60000);
  const b = buckets.get(ip);
  if (!b || b.minute !== minute) {
    buckets.set(ip, { minute, n: 1 });
  } else if (++b.n > 120) {
    return res.status(429).json({ error: 'too_many_requests' });
  }
  if (buckets.size > 50000) buckets.clear();
  next();
}
