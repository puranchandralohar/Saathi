import { db, localDate, now } from './db.js';
import { pushToFamily } from './fcm.js';

// Alert texts in each family member's language. {name} = senior's name, {detail} = medicine name / time.
const TEXTS = {
  sos: {
    en: ['SOS from {name}', '{name} pressed the SOS button. Call them now. {map}'],
    hi: ['{name} ने SOS दबाया', '{name} ने मदद का बटन दबाया है। अभी फ़ोन करें। {map}'],
    bn: ['{name} SOS চেপেছেন', '{name} সাহায্যের বোতাম চেপেছেন। এখনই ফোন করুন। {map}'],
    ta: ['{name} SOS அழுத்தினார்', '{name} உதவி பொத்தானை அழுத்தினார். உடனே அழையுங்கள். {map}'],
    te: ['{name} SOS నొక్కారు', '{name} సహాయ బటన్ నొక్కారు. వెంటనే కాల్ చేయండి. {map}'],
  },
  missed_medicine: {
    en: ['Missed medicine', '{name} has not taken: {detail}'],
    hi: ['दवा छूट गई', '{name} ने यह दवा नहीं ली: {detail}'],
    bn: ['ওষুধ বাদ পড়েছে', '{name} এই ওষুধ খাননি: {detail}'],
    ta: ['மருந்து தவறியது', '{name} இதை எடுக்கவில்லை: {detail}'],
    te: ['మందు మిస్ అయింది', '{name} ఈ మందు తీసుకోలేదు: {detail}'],
  },
  not_good: {
    en: ['{name} is not feeling well', '{name} said "Not good" in today\'s check-in. Please call them.'],
    hi: ['{name} की तबीयत ठीक नहीं', '{name} ने आज कहा कि वे ठीक महसूस नहीं कर रहे। कृपया फ़ोन करें।'],
    bn: ['{name} ভালো নেই', '{name} আজ বলেছেন তিনি ভালো নেই। দয়া করে ফোন করুন।'],
    ta: ['{name} நலமாக இல்லை', '{name} இன்று நலமாக இல்லை என்றார். தயவுசெய்து அழையுங்கள்.'],
    te: ['{name} బాగోలేరు', '{name} ఈరోజు బాగోలేదని చెప్పారు. దయచేసి కాల్ చేయండి.'],
  },
  no_checkin: {
    en: ['No check-in from {name}', '{name} has not checked in today. Their phone may be off. Please call them.'],
    hi: ['{name} ने आज जवाब नहीं दिया', '{name} ने आज हाल-चाल नहीं बताया। शायद फ़ोन बंद है। कृपया फ़ोन करें।'],
    bn: ['{name} আজ সাড়া দেননি', '{name} আজ চেক-ইন করেননি। ফোন বন্ধ থাকতে পারে। দয়া করে ফোন করুন।'],
    ta: ['{name} இன்று பதில் இல்லை', '{name} இன்று செக்-இன் செய்யவில்லை. போன் அணைந்திருக்கலாம். அழையுங்கள்.'],
    te: ['{name} నుండి స్పందన లేదు', '{name} ఈరోజు చెక్-ఇన్ చేయలేదు. ఫోన్ ఆఫ్ అయి ఉండవచ్చు. కాల్ చేయండి.'],
  },
};

function fill(s, vars) {
  return s.replace(/\{(\w+)\}/g, (_, k) => vars[k] ?? '').trim();
}

/**
 * Stores an alert and pushes it to linked family members.
 * @param {object} senior  devices row
 * @param {'sos'|'missed_medicine'|'not_good'|'no_checkin'} type
 * @param {{detail?:string, lat?:number, lng?:number}} info
 */
export async function raiseAlert(senior, type, info = {}) {
  const map =
    Number.isFinite(info.lat) && Number.isFinite(info.lng)
      ? `https://maps.google.com/?q=${info.lat.toFixed(6)},${info.lng.toFixed(6)}`
      : '';
  const payload = { detail: info.detail || '', map };
  db.prepare('INSERT INTO alerts (senior_id, type, day, payload, created_at) VALUES (?, ?, ?, ?, ?)').run(
    senior.id,
    type,
    localDate(now(), senior.timezone),
    JSON.stringify(payload),
    now(),
  );
  const vars = { name: senior.name || 'Your family member', detail: payload.detail, map };
  try {
    return await pushToFamily(
      senior.id,
      (lang) => {
        const [title, body] = (TEXTS[type][lang] || TEXTS[type].en).map((s) => fill(s, vars));
        return { title, body };
      },
      { type, mapUrl: map, seniorName: senior.name },
    );
  } catch (e) {
    console.error('[alerts] push failed', e.message);
    return 0;
  }
}

export function alertExists(seniorId, type, day) {
  return !!db.prepare('SELECT 1 FROM alerts WHERE senior_id = ? AND type = ? AND day = ?').get(seniorId, type, day);
}
