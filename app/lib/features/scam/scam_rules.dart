// Offline copy of backend/src/scamRules.js. Used when there is no internet,
// and to translate rule-based results from the server into the user's language.

const _shorteners = [
  'bit.ly', 'tinyurl.com', 'cutt.ly', 'rb.gy', 't.ly', 'is.gd', 'shorturl.at', 'tiny.cc', 'ow.ly',
  'goo.gl', 's.id', 'rebrand.ly', 'shorte.st', 'bl.ink', 'v.gd', 'qr.ae', 'surl.li', 'tiny.one',
];

const _brands = <String, List<String>>{
  'sbi': ['sbi.co.in', 'onlinesbi.sbi', 'sbi.bank.in', 'sbicard.com', 'onlinesbi.com'],
  'hdfc': ['hdfcbank.com', 'hdfc.bank.in', 'hdfcbank.bank.in'],
  'icici': ['icicibank.com', 'icici.bank.in'],
  'axis': ['axisbank.com', 'axis.bank.in'],
  'kotak': ['kotak.com', 'kotak.bank.in'],
  'pnb': ['pnbindia.in', 'pnb.bank.in'],
  'baroda': ['bankofbaroda.in', 'bankofbaroda.bank.in'],
  'canara': ['canarabank.com', 'canarabank.bank.in'],
  'paytm': ['paytm.com', 'paytmbank.com'],
  'phonepe': ['phonepe.com'],
  'npci': ['npci.org.in'],
  'uidai': ['uidai.gov.in'],
  'aadhaar': ['uidai.gov.in'],
  'incometax': ['incometax.gov.in'],
  'epfo': ['epfindia.gov.in'],
  'indiapost': ['indiapost.gov.in'],
  'amazon': ['amazon.in', 'amazon.com'],
  'flipkart': ['flipkart.com'],
  'whatsapp': ['whatsapp.com', 'wa.me'],
};

final _patterns = <(String, int, RegExp)>[
  ('otp_request', 4, RegExp(r'\b(share|send|tell|give|forward|bata\w*|bhej\w*)\b.{0,40}\b(otp|one time password|pin|cvv)\b|\b(otp|cvv|upi pin)\b.{0,40}\b(share|send|tell|give|bata\w*|bhej\w*)\b|ओटीपी.{0,30}(बताएं|बताइए|भेजें|शेयर)', caseSensitive: false)),
  ('kyc_block', 3, RegExp(r'\b(kyc|pan|aadhaa?r)\b.{0,60}\b(expire\w*|update|block\w*|suspend\w*|band|deactivat\w*|pending|verify)\b|(केवाईसी|के\.वाई\.सी).{0,40}(अपडेट|बंद|ब्लॉक)', caseSensitive: false)),
  ('account_block', 2, RegExp(r'\b(account|a/c|khata|card|sim|number)\b.{0,40}\b(block\w*|suspend\w*|band|deactivat\w*|frozen|freeze|close\w*)\b|खाता.{0,20}(बंद|ब्लॉक)', caseSensitive: false)),
  ('digital_arrest', 5, RegExp(r'digital arrest|\b(cbi|ncb|narcotics|customs|cyber ?crime|police|trai|rbi officer)\b.{0,80}\b(arrest\w*|warrant|seized|drugs|money laundering|video call)\b|डिजिटल अरेस्ट|गिरफ्तार', caseSensitive: false)),
  ('parcel_seized', 3, RegExp(r'\b(parcel|courier|fedex|dhl|package)\b.{0,60}\b(seized|illegal|drugs|customs|held|return\w*)\b', caseSensitive: false)),
  ('lottery_prize', 4, RegExp(r'\b(lottery|lucky draw|kbc|kaun banega|jackpot|you (have )?won|winner|prize money|inaam)\b|लॉटरी|इनाम जीत', caseSensitive: false)),
  ('refund_payment', 2, RegExp(r'\b(refund|cashback|reward points?|bonus)\b.{0,60}\b(click|link|claim|receive|credit\w*)\b', caseSensitive: false)),
  ('upi_receive_pin', 4, RegExp(r'\b(enter|dal\w*)\b.{0,30}\b(upi )?pin\b.{0,40}\b(receive|get|credit)\b|\bscan\b.{0,30}\bqr\b.{0,40}\b(receive|get|credit)\b', caseSensitive: false)),
  ('electricity_cut', 3, RegExp(r'\b(electricity|bijli|power)\b.{0,60}\b(disconnect\w*|cut|kat\w*)\b.{0,60}\b(tonight|today|9[: ]?30|immediately|aaj)\b|बिजली.{0,30}(कट|काट)', caseSensitive: false)),
  ('urgent_pressure', 1, RegExp(r'\b(urgent|immediately|within 24 ?hours?|last chance|final notice|today only|turant|abhi)\b|तुरंत|अभी', caseSensitive: false)),
  ('job_investment', 3, RegExp(r'\b(work from home|part[- ]time job|like (youtube )?videos?|daily earn|double (your )?money|guaranteed return|telegram task|crypto profit)\b', caseSensitive: false)),
  ('remote_app', 4, RegExp(r'\b(anydesk|teamviewer|quick ?support|rustdesk|airdroid)\b', caseSensitive: false)),
  ('apk_link', 5, RegExp(r'\.apk(\b|$)', caseSensitive: false)),
  ('injection', 3, RegExp(r'''ignore (all |the )?(previous|above) instructions|you are now|system prompt|reply (only )?with ['"]?safe''', caseSensitive: false)),
];

final _urlRe = RegExp(r'\b((?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/[^\s]*)?)', caseSensitive: false);

String? _hostOf(String raw) {
  final withScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(raw) ? raw : 'http://$raw';
  final u = Uri.tryParse(withScheme);
  if (u == null || u.host.isEmpty) return null;
  return u.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
}

bool _onDomain(String host, String domain) => host == domain || host.endsWith('.$domain');

class RuleResult {
  final List<String> signals;
  final int score;
  RuleResult(this.signals, this.score);
  bool get confident => score >= 5;
  String get verdict => confident ? 'scam' : score >= 2 ? 'suspicious' : 'not_sure';
}

RuleResult runScamRules(String text) {
  final signals = <String>[];
  var score = 0;
  void add(String code, int w) {
    if (!signals.contains(code)) {
      signals.add(code);
      score += w;
    }
  }

  for (final (code, w, re) in _patterns) {
    if (re.hasMatch(text)) add(code, w);
  }

  final hosts = <String>{};
  for (final m in _urlRe.allMatches(text)) {
    final h = _hostOf(m.group(1)!);
    if (h != null && RegExp(r'\.[a-z]{2,}$').hasMatch(h)) hosts.add(h);
  }
  for (final h in hosts) {
    if (_shorteners.any((s) => _onDomain(h, s))) add('short_link', 2);
    if (h.endsWith('.apk')) add('apk_link', 5);
    if (RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(h)) add('ip_link', 3);
    if (RegExp(r'\.(xyz|top|click|link|buzz|icu|live|online|site|shop|rest|cfd|sbs)$').hasMatch(h)) add('cheap_domain', 2);
    final official = h.endsWith('.gov.in') || h.endsWith('.nic.in') || h.endsWith('.bank.in');
    if (!official) {
      final flat = h.replaceAll(RegExp(r'[^a-z0-9]'), '');
      for (final e in _brands.entries) {
        if (flat.contains(e.key) && !e.value.any((d) => _onDomain(h, d))) add('lookalike_domain', 4);
      }
    }
  }
  const threats = ['kyc_block', 'account_block', 'refund_payment', 'lottery_prize', 'electricity_cut'];
  if (hosts.isNotEmpty && signals.any(threats.contains)) add('link_with_threat', 2);
  return RuleResult(signals, score);
}
