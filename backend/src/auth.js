import crypto from 'node:crypto';
import { db, now } from './db.js';

export function sha256(s) {
  return crypto.createHash('sha256').update(s).digest('hex');
}

function safeEqual(a, b) {
  const ba = Buffer.from(String(a));
  const bb = Buffer.from(String(b));
  return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
}

/** Every request must carry the shared app token. Stops casual scripted abuse of the endpoints. */
export function requireAppToken(req, res, next) {
  const expected = process.env.APP_TOKEN;
  if (!expected) return res.status(500).json({ error: 'server_misconfigured' });
  if (!safeEqual(req.get('X-App-Token') || '', expected)) {
    return res.status(401).json({ error: 'bad_app_token' });
  }
  next();
}

/** Authorization: Bearer <deviceId>.<secret>  — issued once by /v1/devices/register. */
export function requireDevice(req, res, next) {
  const header = req.get('Authorization') || '';
  const m = header.match(/^Bearer ([a-f0-9-]{36})\.([A-Za-z0-9_-]{20,100})$/);
  if (!m) return res.status(401).json({ error: 'no_device_token' });
  const device = db.prepare('SELECT * FROM devices WHERE id = ?').get(m[1]);
  if (!device || !safeEqual(device.secret_hash, sha256(m[2]))) {
    return res.status(401).json({ error: 'bad_device_token' });
  }
  db.prepare('UPDATE devices SET last_seen_at = ? WHERE id = ?').run(now(), device.id);
  req.device = device;
  next();
}

export function requireRole(role) {
  return (req, res, next) => {
    if (req.device?.role !== role) return res.status(403).json({ error: `only_${role}` });
    next();
  };
}

/** Family device may access this senior only if linked. Loads req.senior and req.consent. */
export function requireLinkedSenior(req, res, next) {
  const seniorId = req.params.seniorId;
  const link = db.prepare('SELECT 1 FROM links WHERE senior_id = ? AND family_id = ?').get(seniorId, req.device.id);
  if (!link) return res.status(404).json({ error: 'not_linked' });
  req.senior = db.prepare('SELECT * FROM devices WHERE id = ?').get(seniorId);
  req.consent = db.prepare('SELECT * FROM consents WHERE senior_id = ?').get(seniorId) || {};
  next();
}

export function newSecret() {
  return crypto.randomBytes(32).toString('base64url');
}
