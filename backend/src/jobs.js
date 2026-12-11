import { db, localDate, localHour, now, housekeeping } from './db.js';
import { raiseAlert, alertExists } from './alerts.js';

/**
 * Every 10 minutes: for each senior who shares check-ins with at least one family member,
 * if it is past the deadline hour in their timezone and they have not checked in today, alert family once.
 * Server-side so it still works when the senior's phone is switched off.
 */
export async function checkinWatchdog() {
  const deadline = Number(process.env.CHECKIN_DEADLINE_HOUR || 19);
  const seniors = db
    .prepare(
      `SELECT d.*, s.checkin_date FROM devices d
       JOIN consents c ON c.senior_id = d.id AND c.share_checkin = 1
       LEFT JOIN status s ON s.senior_id = d.id
       WHERE d.role = 'senior' AND EXISTS (SELECT 1 FROM links l WHERE l.senior_id = d.id)`,
    )
    .all();
  const t = now();
  for (const senior of seniors) {
    const today = localDate(t, senior.timezone);
    if (localHour(t, senior.timezone) < deadline) continue;
    if (senior.checkin_date === today) continue;
    if (localDate(senior.created_at, senior.timezone) === today) continue; // registered today
    if (alertExists(senior.id, 'no_checkin', today)) continue;
    await raiseAlert(senior, 'no_checkin');
  }
}

export function startJobs() {
  const run = async () => {
    try {
      await checkinWatchdog();
      housekeeping();
    } catch (e) {
      console.error('[jobs]', e);
    }
  };
  setTimeout(run, 15_000);
  setInterval(run, 10 * 60 * 1000);
}
