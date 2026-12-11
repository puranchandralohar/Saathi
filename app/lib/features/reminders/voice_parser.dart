/// Turns a spoken sentence into a reminder, offline.
/// Handles English and common Hindi/Bengali/Tamil/Telugu words for days and times, e.g.
///   "remind me of the doctor on Friday at 5"     -> Doctor, next Friday 5:00 PM (once)
///   "BP tablet every day at 8 in the morning"     -> BP tablet, daily 08:00
///   "kal subah 7 baje walk"                        -> Walk, tomorrow 07:00
class ParsedReminder {
  final String title;
  final int? hour;
  final int minute;
  final bool daily;
  final DateTime? date; // for one-time reminders
  final String kind;

  ParsedReminder({required this.title, required this.hour, required this.minute, required this.daily, required this.date, required this.kind});

  bool get hasTime => hour != null;
  String get time => '${hour!.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

const _weekdays = <String, int>{
  // English
  'monday': 1, 'tuesday': 2, 'wednesday': 3, 'thursday': 4, 'friday': 5, 'saturday': 6, 'sunday': 7,
  // Hindi (Devanagari + Roman)
  'सोमवार': 1, 'मंगलवार': 2, 'बुधवार': 3, 'गुरुवार': 4, 'बृहस्पतिवार': 4, 'शुक्रवार': 5, 'शनिवार': 6, 'रविवार': 7,
  'somvar': 1, 'mangalvar': 2, 'budhvar': 3, 'guruvar': 4, 'shukravar': 5, 'shanivar': 6, 'ravivar': 7,
  // Bengali
  'সোমবার': 1, 'মঙ্গলবার': 2, 'বুধবার': 3, 'বৃহস্পতিবার': 4, 'শুক্রবার': 5, 'শনিবার': 6, 'রবিবার': 7,
  // Tamil
  'திங்கள்': 1, 'செவ்வாய்': 2, 'புதன்': 3, 'வியாழன்': 4, 'வெள்ளி': 5, 'சனி': 6, 'ஞாயிறு': 7,
  // Telugu
  'సోమవారం': 1, 'మంగళవారం': 2, 'బుధవారం': 3, 'గురువారం': 4, 'శుక్రవారం': 5, 'శనివారం': 6, 'ఆదివారం': 7,
};

const _tomorrow = ['tomorrow', 'कल', 'kal', 'আগামীকাল', 'কাল', 'நாளை', 'రేపు'];
const _today = ['today', 'आज', 'aaj', 'আজ', 'இன்று', 'ఈరోజు', 'ఈ రోజు'];
const _daily = ['every day', 'everyday', 'daily', 'each day', 'रोज़', 'रोज', 'हर दिन', 'roz', 'rozana', 'প্রতিদিন', 'রোজ', 'தினமும்', 'ప్రతిరోజూ', 'రోజూ'];
const _pm = ['pm', 'p.m.', 'evening', 'night', 'afternoon', 'शाम', 'रात', 'दोपहर', 'shaam', 'raat', 'dopahar', 'সন্ধ্যা', 'রাত', 'দুপুর', 'বিকেল', 'மாலை', 'இரவு', 'மதியம்', 'సాయంత్రం', 'రాత్రి', 'మధ్యాహ్నం'];
const _am = ['am', 'a.m.', 'morning', 'सुबह', 'subah', 'সকাল', 'காலை', 'ఉదయం'];
const _medicineWords = ['tablet', 'medicine', 'pill', 'dose', 'insulin', 'syrup', 'दवा', 'गोली', 'dawa', 'goli', 'ওষুধ', 'মাত্রা', 'மருந்து', 'மாத்திரை', 'మందు', 'మాత్ర'];
const _appointmentWords = ['doctor', 'appointment', 'meeting', 'hospital', 'clinic', 'डॉक्टर', 'अस्पताल', 'ডাক্তার', 'டாக்டர்', 'மருத்துவர்', 'డాక్టర్'];

const _fillers = [
  'remind me to', 'remind me of', 'remind me about', 'remind me', 'please', 'set a reminder for', 'set a reminder', 'reminder for', 'reminder',
  'in the', 'on', 'at', 'the', 'of', 'o\'clock', 'oclock',
  'याद दिलाना', 'याद दिलाओ', 'याद दिला देना', 'की', 'को', 'के', 'बजे', 'baje', 'yaad dilana', 'yaad dilao', 'ki', 'ko',
  'মনে করিয়ে দিও', 'মনে করিও', 'টায়', 'টা', 'নিয়ে',
  'நினைவூட்டு', 'மணிக்கு', 'மணி',
  'గుర్తు చేయి', 'గంటలకు', 'గంటకు',
];

ParsedReminder parseReminder(String input, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  // Normalise Devanagari and Bengali digits to 0-9, and drop punctuation (but keep "5.30" / "5:30").
  var normalised = input.toLowerCase();
  const devanagari = '०१२३४५६७८९';
  const bengali = '০১২৩৪৫৬৭৮৯';
  for (var i = 0; i < 10; i++) {
    normalised = normalised.replaceAll(devanagari[i], '$i').replaceAll(bengali[i], '$i');
  }
  normalised = normalised.replaceAll(RegExp(r'[,!?।]'), ' ').replaceAll(RegExp(r'\.(?!\d)'), ' ');
  var text = ' $normalised ';

  bool takeWord(List<String> words) {
    for (final w in words) {
      final re = RegExp('(^|\\s)${RegExp.escape(w)}(?=\\s)');
      if (re.hasMatch(text)) {
        text = text.replaceFirst(re, ' ');
        return true;
      }
    }
    return false;
  }

  final daily = takeWord(_daily);
  final isPm = takeWord(_pm);
  final isAm = !isPm && takeWord(_am);

  // Time: "5", "5:30", "5.30", "17:00", "5pm". Prefer a number next to "at", "baje", "pm" etc.
  int? hour;
  var minute = 0;
  final matches = RegExp(r'(^|\s)(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?(?=\s)').allMatches(text).toList();
  RegExpMatch? tm;
  for (final m in matches) {
    final before = text.substring(0, m.start).trimRight();
    final after = text.substring(m.end).trimLeft();
    if (m.group(4) != null ||
        RegExp(r'(at|@|by)$').hasMatch(before) ||
        RegExp(r"^(baje|बजे|o'clock|oclock|টায়|টা|மணி|గంట)").hasMatch(after)) {
      tm = m;
      break;
    }
  }
  tm ??= matches.isEmpty ? null : matches.last;
  if (tm != null) {
    hour = int.parse(tm.group(2)!);
    minute = tm.group(3) != null ? int.parse(tm.group(3)!) : 0;
    final suffix = tm.group(4);
    text = text.replaceFirst(tm.group(0)!, ' ');
    if (hour > 23 || minute > 59) {
      hour = null;
      minute = 0;
    } else if (suffix == 'pm' || isPm) {
      if (hour < 12) hour += 12;
    } else if (suffix == 'am' || isAm) {
      if (hour == 12) hour = 0;
    } else if (hour >= 1 && hour <= 6) {
      hour += 12; // "at 5" most likely means 5 PM
    }
  }
  // half past / साढ़े
  if (hour != null && takeWord(['half past', 'साढ़े', 'sadhe'])) minute = 30;

  // Date
  DateTime? date;
  if (!daily) {
    final today = DateTime(clock.year, clock.month, clock.day);
    if (takeWord(_tomorrow)) {
      date = today.add(const Duration(days: 1));
    } else if (takeWord(_today)) {
      date = today;
    } else {
      for (final e in _weekdays.entries) {
        if (takeWord([e.key])) {
          var diff = (e.value - today.weekday) % 7;
          if (diff == 0 && hour != null && DateTime(today.year, today.month, today.day, hour, minute).isBefore(clock)) diff = 7;
          date = today.add(Duration(days: diff));
          break;
        }
      }
    }
    // A time with no day: today if still ahead, else tomorrow.
    if (date == null && hour != null) {
      final t = DateTime(today.year, today.month, today.day, hour, minute);
      date = t.isAfter(clock) ? today : today.add(const Duration(days: 1));
    }
  }

  for (var i = 0; i < 3; i++) {
    takeWord(_fillers);
  }
  for (final f in _fillers) {
    takeWord([f]);
  }
  var title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isNotEmpty) title = title[0].toUpperCase() + title.substring(1);

  final lower = input.toLowerCase();
  final kind = _medicineWords.any(lower.contains)
      ? 'medicine'
      : _appointmentWords.any(lower.contains)
          ? 'appointment'
          : 'routine';

  return ParsedReminder(title: title, hour: hour, minute: minute, daily: daily, date: date, kind: kind);
}
