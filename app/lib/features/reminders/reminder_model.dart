import 'package:intl/intl.dart';

import '../../core/strings.dart';

/// A reminder rings at one time of day, either on chosen weekdays or once on a date.
/// days: digits 1-7 where 1 = Monday (same as DateTime.weekday).
class Reminder {
  final String id;
  final int nid; // small local number used to build notification ids
  final String title;
  final String kind; // medicine | routine | appointment
  final String time; // HH:mm
  final String days;
  final String? onceDate; // yyyy-MM-dd for one-time reminders
  final bool active;
  final bool deleted;
  final int updatedAt;
  final String updatedBy;

  const Reminder({
    required this.id,
    required this.nid,
    required this.title,
    required this.kind,
    required this.time,
    required this.days,
    required this.onceDate,
    required this.active,
    required this.deleted,
    required this.updatedAt,
    required this.updatedBy,
  });

  int get hour => int.parse(time.split(':')[0]);
  int get minute => int.parse(time.split(':')[1]);
  bool get isMedicine => kind == 'medicine';

  Reminder copyWith({String? title, String? kind, String? time, String? days, String? onceDate, bool clearOnce = false, bool? active, bool? deleted, int? updatedAt, String? updatedBy, int? nid}) => Reminder(
        id: id,
        nid: nid ?? this.nid,
        title: title ?? this.title,
        kind: kind ?? this.kind,
        time: time ?? this.time,
        days: days ?? this.days,
        onceDate: clearOnce ? null : (onceDate ?? this.onceDate),
        active: active ?? this.active,
        deleted: deleted ?? this.deleted,
        updatedAt: updatedAt ?? this.updatedAt,
        updatedBy: updatedBy ?? this.updatedBy,
      );

  factory Reminder.fromRow(Map<String, Object?> r) => Reminder(
        id: r['id'] as String,
        nid: r['nid'] as int,
        title: r['title'] as String,
        kind: r['kind'] as String,
        time: r['time'] as String,
        days: r['days'] as String,
        onceDate: r['once_date'] as String?,
        active: (r['active'] as int) == 1,
        deleted: (r['deleted'] as int) == 1,
        updatedAt: r['updated_at'] as int,
        updatedBy: r['updated_by'] as String,
      );

  Map<String, Object?> toRow({required bool dirty}) => {
        'id': id,
        'nid': nid,
        'title': title,
        'kind': kind,
        'time': time,
        'days': days,
        'once_date': onceDate,
        'active': active ? 1 : 0,
        'deleted': deleted ? 1 : 0,
        'updated_at': updatedAt,
        'updated_by': updatedBy,
        'dirty': dirty ? 1 : 0,
      };

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'kind': kind,
        'time': time,
        'days': days,
        'onceDate': onceDate,
        'active': active,
        'deleted': deleted,
        'updatedAt': updatedAt,
      };

  factory Reminder.fromJson(Map<String, dynamic> j, {int nid = 0}) => Reminder(
        id: j['id'] as String,
        nid: nid,
        title: (j['title'] ?? '') as String,
        kind: (j['kind'] ?? 'medicine') as String,
        time: j['time'] as String,
        days: (j['days'] ?? '1234567') as String,
        onceDate: j['onceDate'] as String?,
        active: j['active'] != false,
        deleted: j['deleted'] == true,
        updatedAt: (j['updatedAt'] as num).toInt(),
        updatedBy: (j['updatedBy'] ?? 'senior') as String,
      );

  /// All ring times in [from, to].
  List<DateTime> occurrencesBetween(DateTime from, DateTime to) {
    if (!active || deleted) return const [];
    final out = <DateTime>[];
    if (onceDate != null) {
      final d = DateTime.tryParse(onceDate!);
      if (d != null) {
        final t = DateTime(d.year, d.month, d.day, hour, minute);
        if (!t.isBefore(from) && !t.isAfter(to)) out.add(t);
      }
      return out;
    }
    var day = DateTime(from.year, from.month, from.day);
    while (!day.isAfter(to)) {
      final t = DateTime(day.year, day.month, day.day, hour, minute);
      if (days.contains('${t.weekday}') && !t.isBefore(from) && !t.isAfter(to)) out.add(t);
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return out;
  }

  DateTime? nextOccurrence(DateTime after) {
    final list = occurrencesBetween(after, after.add(const Duration(days: 8)));
    return list.isEmpty ? null : list.first;
  }

  /// "8:00 AM, every day" / "5:00 PM, Friday 12 Dec" in the user's language.
  String describe() {
    final t = formatTime(hour, minute);
    if (onceDate != null) {
      final d = DateTime.tryParse(onceDate!);
      return d == null ? t : '$t, ${formatDay(d)}';
    }
    if (days.length == 7) return '$t, ${tr('every_day')}';
    final names = days.split('').map((c) => weekdayName(int.parse(c))).join(', ');
    return '$t, $names';
  }
}

String formatTime(int hour, int minute) => DateFormat.jm(_locale()).format(DateTime(2000, 1, 1, hour, minute));

String formatDay(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final that = DateTime(d.year, d.month, d.day);
  if (that == today) return tr('today');
  if (that == today.add(const Duration(days: 1))) return tr('tomorrow');
  return DateFormat('EEEE d MMM', _locale()).format(d);
}

String weekdayName(int weekday) {
  // 2024-01-01 was a Monday.
  return DateFormat.EEEE(_locale()).format(DateTime(2024, 1, weekday));
}

String _locale() => Tr.lang == 'en' ? 'en_IN' : Tr.lang;
