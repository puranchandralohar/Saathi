import admin from 'firebase-admin';
import { db } from './db.js';

let messaging = null;

export function initFcm() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw) {
    console.warn('[fcm] FIREBASE_SERVICE_ACCOUNT not set: push alerts are disabled (alerts are still stored).');
    return;
  }
  try {
    const json = raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8');
    const credentials = JSON.parse(json);
    admin.initializeApp({ credential: admin.credential.cert(credentials) });
    messaging = admin.messaging();
    console.log('[fcm] Firebase push ready for project', credentials.project_id);
  } catch (e) {
    console.error('[fcm] Could not read FIREBASE_SERVICE_ACCOUNT:', e.message);
  }
}

export function fcmEnabled() {
  return messaging !== null;
}

const clearToken = db.prepare('UPDATE devices SET fcm_token = NULL WHERE fcm_token = ?');

async function sendToTokens(tokens, build) {
  if (!messaging || tokens.length === 0) return 0;
  const res = await messaging.sendEach(tokens.map(build));
  res.responses.forEach((r, i) => {
    const code = r.error?.code;
    if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token') {
      clearToken.run(tokens[i]);
    } else if (r.error) {
      console.warn('[fcm] send error', code);
    }
  });
  return res.successCount;
}

/**
 * Visible, high-priority alert to every family device linked to this senior.
 * @param {(lang:string)=>{title:string, body:string}} textFor  builds the text in each family member's language
 */
export async function pushToFamily(seniorId, textFor, data = {}) {
  const rows = db
    .prepare(
      `SELECT d.fcm_token, d.language FROM links l JOIN devices d ON d.id = l.family_id
       WHERE l.senior_id = ? AND d.fcm_token IS NOT NULL`,
    )
    .all(seniorId);
  const langByToken = new Map(rows.map((r) => [r.fcm_token, r.language]));
  const stringData = Object.fromEntries(Object.entries({ ...data, seniorId }).map(([k, v]) => [k, String(v ?? '')]));
  return sendToTokens([...langByToken.keys()], (token) => ({
    token,
    notification: textFor(langByToken.get(token)),
    data: stringData,
    android: {
      priority: 'high',
      notification: { channelId: 'saathi_family_alerts', sound: 'default', defaultVibrateTimings: true },
    },
  }));
}

/** Silent data message telling the senior's phone to pull reminders now. */
export async function pushSyncToSenior(seniorId) {
  const row = db.prepare('SELECT fcm_token FROM devices WHERE id = ?').get(seniorId);
  if (!row?.fcm_token) return 0;
  return sendToTokens([row.fcm_token], (token) => ({
    token,
    data: { type: 'sync_reminders' },
    android: { priority: 'high' },
  }));
}
