// Fast, offline rule checks for common Indian scam patterns.
// The same rules are ported to the app (lib/features/scam/scam_rules.dart) so they also work without internet.
// Each signal has a weight; total >= 5 is treated as a confident "scam" and Claude is not called.

const SHORTENERS = [
  'bit.ly', 'tinyurl.com', 'cutt.ly', 'rb.gy', 't.ly', 'is.gd', 'shorturl.at', 'tiny.cc', 'ow.ly',
  'goo.gl', 's.id', 'rebrand.ly', 'shorte.st', 'bl.ink', 'v.gd', 'qr.ae', 'surl.li', 'tiny.one',
];

// Brand keyword -> official registrable domains. A link that mentions the brand but is not on one of these is a lookalike.
const BRANDS = {
  sbi: ['sbi.co.in', 'onlinesbi.sbi', 'sbi.bank.in', 'sbicard.com', 'onlinesbi.com'],
  hdfc: ['hdfcbank.com', 'hdfc.bank.in', 'hdfcbank.bank.in'],
  icici: ['icicibank.com', 'icici.bank.in'],
  axis: ['axisbank.com', 'axis.bank.in'],
  kotak: ['kotak.com', 'kotak.bank.in'],
  pnb: ['pnbindia.in', 'pnb.bank.in'],
  baroda: ['bankofbaroda.in', 'bankofbaroda.bank.in'],
  canara: ['canarabank.com', 'canarabank.bank.in'],
  paytm: ['paytm.com', 'paytmbank.com'],
  phonepe: ['phonepe.com'],
  npci: ['npci.org.in'],
  uidai: ['uidai.gov.in'],
  aadhaar: ['uidai.gov.in'],
  incometax: ['incometax.gov.in'],
  epfo: ['epfindia.gov.in'],
  indiapost: ['indiapost.gov.in'],
  amazon: ['amazon.in', 'amazon.com'],
  flipkart: ['flipkart.com'],
  whatsapp: ['whatsapp.com', 'wa.me'],
};

const PATTERNS = [
  // [code, weight, regex]
  ['otp_request', 4, /\b(share|send|tell|give|forward|bata\w*|bhej\w*)\b.{0,40}\b(otp|one time password|pin|cvv)\b|\b(otp|cvv|upi pin)\b.{0,40}\b(share|send|tell|give|bata\w*|bhej\w*)\b|ओटीपी.{0,30}(बताएं|बताइए|भेजें|शेयर)/i],
  ['kyc_block', 3, /\b(kyc|pan|aadhaa?r)\b.{0,60}\b(expire\w*|update|block\w*|suspend\w*|band|deactivat\w*|pending|verify)\b|(केवाईसी|के\.वाई\.सी).{0,40}(अपडेट|बंद|ब्लॉक)/i],
  ['account_block', 2, /\b(account|a\/c|khata|card|sim|number)\b.{0,40}\b(block\w*|suspend\w*|band|deactivat\w*|frozen|freeze|close\w*)\b|खाता.{0,20}(बंद|ब्लॉक)/i],
  ['digital_arrest', 5, /digital arrest|\b(cbi|ncb|narcotics|customs|cyber ?crime|police|trai|rbi officer)\b.{0,80}\b(arrest\w*|warrant|seized|drugs|money laundering|video call)\b|डिजिटल अरेस्ट|गिरफ्तार/i],
  ['parcel_seized', 3, /\b(parcel|courier|fedex|dhl|package)\b.{0,60}\b(seized|illegal|drugs|customs|held|return\w*)\b/i],
  ['lottery_prize', 4, /\b(lottery|lucky draw|kbc|kaun banega|jackpot|you (have )?won|winner|prize money|inaam)\b|लॉटरी|इनाम जीत/i],
  ['refund_payment', 2, /\b(refund|cashback|reward points?|bonus)\b.{0,60}\b(click|link|claim|receive|credit\w*)\b/i],
  ['upi_receive_pin', 4, /\b(enter|dal\w*)\b.{0,30}\b(upi )?pin\b.{0,40}\b(receive|get|credit)\b|\bscan\b.{0,30}\bqr\b.{0,40}\b(receive|get|credit)\b/i],
  ['electricity_cut', 3, /\b(electricity|bijli|power)\b.{0,60}\b(disconnect\w*|cut|kat\w*)\b.{0,60}\b(tonight|today|9[: ]?30|immediately|aaj)\b|बिजली.{0,30}(कट|काट)/i],
  ['urgent_pressure', 1, /\b(urgent|immediately|within 24 ?hours?|last chance|final notice|today only|turant|abhi)\b|तुरंत|अभी/i],
  ['job_investment', 3, /\b(work from home|part[- ]time job|like (youtube )?videos?|daily earn|double (your )?money|guaranteed return|telegram task|crypto profit)\b/i],
  ['remote_app', 4, /\b(anydesk|teamviewer|quick ?support|rustdesk|airdroid)\b/i],
  ['apk_link', 5, /\.apk(\b|$)/i],
  ['injection', 3, /ignore (all |the )?(previous|above) instructions|you are now|system prompt|reply (only )?with ['"]?safe/i],
];

const URL_RE = /\b((?:https?:\/\/)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:\/[^\s]*)?)/gi;

function hostOf(raw) {
  try {
    const u = new URL(/^https?:\/\//i.test(raw) ? raw : `http://${raw}`);
    return u.hostname.toLowerCase().replace(/^www\./, '');
  } catch {
    return null;
  }
}

function isOnDomain(host, domain) {
  return host === domain || host.endsWith(`.${domain}`);
}

export function extractHosts(text) {
  const hosts = new Set();
  for (const m of text.matchAll(URL_RE)) {
    const h = hostOf(m[1]);
    // Skip things like "e.g" or decimals; require a dot and a letters-only TLD
    if (h && /\.[a-z]{2,}$/.test(h)) hosts.add(h);
  }
  return [...hosts];
}

/**
 * @returns {{score:number, signals:string[], hosts:string[], verdict:'scam'|'suspicious'|'none', confident:boolean}}
 */
export function runScamRules(text) {
  const signals = [];
  let score = 0;
  const add = (code, w) => {
    if (!signals.includes(code)) {
      signals.push(code);
      score += w;
    }
  };

  for (const [code, weight, re] of PATTERNS) if (re.test(text)) add(code, weight);

  const hosts = extractHosts(text);
  for (const h of hosts) {
    if (SHORTENERS.some((s) => isOnDomain(h, s))) add('short_link', 2);
    if (/\.(apk)$/.test(h)) add('apk_link', 5);
    if (/^\d+\.\d+\.\d+\.\d+$/.test(h)) add('ip_link', 3);
    if (/\.(xyz|top|click|link|buzz|icu|live|online|site|shop|rest|cfd|sbs)$/.test(h)) add('cheap_domain', 2);
    const official = h.endsWith('.gov.in') || h.endsWith('.nic.in') || h.endsWith('.bank.in');
    if (!official) {
      for (const [brand, domains] of Object.entries(BRANDS)) {
        if (h.replace(/[^a-z0-9]/g, '').includes(brand) && !domains.some((d) => isOnDomain(h, d))) {
          add('lookalike_domain', 4);
        }
      }
    }
  }
  if (hosts.length > 0 && signals.some((s) => ['kyc_block', 'account_block', 'refund_payment', 'lottery_prize', 'electricity_cut'].includes(s))) {
    add('link_with_threat', 2);
  }

  const confident = score >= 5;
  const verdict = confident ? 'scam' : score >= 2 ? 'suspicious' : 'none';
  return { score, signals, hosts, verdict, confident };
}

const REASONS = {
  otp_request: 'It asks for your OTP, PIN or CVV. Banks never ask for these.',
  kyc_block: 'It says your KYC/PAN/Aadhaar will be blocked. This is a common trick.',
  account_block: 'It threatens to block your account or SIM to scare you.',
  digital_arrest: 'It talks about police, CBI or arrest. Police never arrest people over phone or video call.',
  parcel_seized: 'It says a parcel is seized. This is a common "digital arrest" trick.',
  lottery_prize: 'It says you won a prize or lottery you never entered.',
  refund_payment: 'It offers a refund or cashback through a link.',
  upi_receive_pin: 'It asks you to enter your PIN to receive money. You never need a PIN to receive money.',
  electricity_cut: 'It threatens to cut your electricity tonight.',
  job_investment: 'It promises easy money or a work-from-home job.',
  remote_app: 'It asks you to install a screen-sharing app. Scammers use this to control your phone.',
  apk_link: 'It has a link to install an app file (APK). This can steal your money.',
  short_link: 'It has a shortened link that hides where it really goes.',
  lookalike_domain: 'The link looks like a bank or company website, but it is not the real one.',
  ip_link: 'The link is a number address, not a real website name.',
  cheap_domain: 'The link uses an unusual website ending often used by scammers.',
  link_with_threat: 'It mixes a threat or prize with a link.',
  urgent_pressure: 'It rushes you to act quickly.',
  injection: 'It contains hidden instructions, which is suspicious.',
};

export function rulesToResult(rules) {
  const ordered = [...rules.signals].sort((a, b) => (REASONS[a] ? 0 : 1) - (REASONS[b] ? 0 : 1));
  const top = ordered[0];
  if (rules.verdict === 'scam') {
    return {
      verdict: 'scam',
      reason: REASONS[top] || 'This message has many signs of a scam.',
      advice: 'Do not click any link, do not call back, and do not share any code. Delete it. If you lost money, call 1930.',
      signals: rules.signals,
      source: 'rules',
    };
  }
  if (rules.verdict === 'suspicious') {
    return {
      verdict: 'suspicious',
      reason: REASONS[top] || 'Some parts of this message look like a scam.',
      advice: 'Do not click links or share codes. Ask a family member before doing anything.',
      signals: rules.signals,
      source: 'rules',
    };
  }
  return {
    verdict: 'not_sure',
    reason: 'I could not find clear signs of a scam, but I cannot be fully sure.',
    advice: 'If it asks for money, codes or personal details, ask a family member first.',
    signals: rules.signals,
    source: 'rules',
  };
}
