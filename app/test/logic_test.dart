import 'package:flutter_test/flutter_test.dart';
import 'package:saathi/features/reminders/reminder_model.dart';
import 'package:saathi/features/reminders/voice_parser.dart';
import 'package:saathi/features/scam/scam_rules.dart';

void main() {
  // Wednesday 10 Dec 2025, 10:00
  final now = DateTime(2025, 12, 10, 10, 0);

  group('voice parser', () {
    test('doctor on Friday at 5', () {
      final p = parseReminder('remind me of the doctor on Friday at 5', now: now);
      expect(p.title, 'Doctor');
      expect(p.time, '17:00');
      expect(p.daily, isFalse);
      expect(p.date, DateTime(2025, 12, 12));
      expect(p.kind, 'appointment');
    });

    test('daily medicine in the morning', () {
      final p = parseReminder('BP tablet every day at 8 in the morning', now: now);
      expect(p.title, 'Bp tablet');
      expect(p.time, '08:00');
      expect(p.daily, isTrue);
      expect(p.kind, 'medicine');
    });

    test('prefers the number next to "at"', () {
      final p = parseReminder('take 2 tablets at 9 pm', now: now);
      expect(p.time, '21:00');
    });

    test('Hindi: kal subah 7 baje walk', () {
      final p = parseReminder('kal subah 7 baje walk', now: now);
      expect(p.time, '07:00');
      expect(p.date, DateTime(2025, 12, 11));
      expect(p.title.toLowerCase(), 'walk');
    });

    test('Hindi Devanagari digits', () {
      final p = parseReminder('रोज़ रात ९ बजे दवा', now: now);
      expect(p.time, '21:00');
      expect(p.daily, isTrue);
      expect(p.kind, 'medicine');
    });

    test('no time found', () {
      expect(parseReminder('call the plumber', now: now).hasTime, isFalse);
    });
  });

  group('reminder occurrences', () {
    final r = Reminder(id: 'x', nid: 1, title: 'BP', kind: 'medicine', time: '08:00', days: '135', onceDate: null, active: true, deleted: false, updatedAt: 0, updatedBy: 'senior');
    test('weekdays only', () {
      final list = r.occurrencesBetween(DateTime(2025, 12, 8), DateTime(2025, 12, 14, 23));
      expect(list.map((d) => d.weekday).toList(), [1, 3, 5]);
    });
    test('once date', () {
      final once = r.copyWith(onceDate: '2025-12-12');
      expect(once.occurrencesBetween(DateTime(2025, 12, 1), DateTime(2025, 12, 31)), [DateTime(2025, 12, 12, 8)]);
    });
  });

  group('scam rules (offline)', () {
    test('fake KYC link is a scam', () {
      expect(runScamRules('Your SBI KYC will expire today. Update: http://sbi-kyc-update.xyz/login').verdict, 'scam');
    });
    test('digital arrest is a scam', () {
      expect(runScamRules('CBI officer here, you are under digital arrest, stay on video call').verdict, 'scam');
    });
    test('APK link is a scam', () {
      expect(runScamRules('Install now https://bit.ly/x/pmkisan.apk').verdict, 'scam');
    });
    test('real bank domain is fine', () {
      expect(runScamRules('Statement ready at https://www.hdfcbank.com').signals, isNot(contains('lookalike_domain')));
    });
    test('family message is not flagged', () {
      expect(runScamRules('Papa I will reach home by 7, please eat on time').verdict, 'not_sure');
    });
  });
}
