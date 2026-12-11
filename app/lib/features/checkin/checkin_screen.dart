import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/api.dart';
import '../../core/db.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../contacts/contacts.dart';
import '../reminders/scheduler.dart';

final checkinVersion = NotifierProvider<_CkV, int>(_CkV.new);

class _CkV extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final checkedInTodayProvider = FutureProvider.autoDispose<bool>((ref) async {
  ref.watch(checkinVersion);
  final db = await AppDb.get();
  return (await db.query('checkins', where: 'date = ?', whereArgs: [dateKey(DateTime.now())])).isNotEmpty;
});

/// Asks "How are you feeling?" by voice. "Not good" alerts family (if the senior allowed it).
class CheckinScreen extends ConsumerStatefulWidget {
  const CheckinScreen({super.key});
  @override
  ConsumerState<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends ConsumerState<CheckinScreen> {
  String? _answer;

  String get _question => tr('checkin_question', {'greeting': greetingFor(DateTime.now()), 'name': prefs.getString('name') ?? ''});

  Future<void> _record(String mood) async {
    final db = await AppDb.get();
    await db.insert('checkins', {'date': dateKey(DateTime.now()), 'mood': mood, 'at': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await AppDb.addHistory('checkin', mood);
    await Api.enqueue('POST', '/checkin', {'mood': mood});
    ref.read(checkinVersion.notifier).bump();
    Scheduler.rescheduleAll(); // removes today's check-in reminder
    final hasFamily = prefs.getBool('hasFamilyLink') ?? false;
    final msg = mood == 'good' ? tr('checkin_thanks_good') : (hasFamily ? tr('checkin_thanks_bad') : tr('checkin_thanks_bad_nofamily'));
    setState(() => _answer = mood);
    await Voice.say(msg);
    if (mood == 'good') {
      await Future.delayed(const Duration(seconds: 1));
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SaathiPage(
      title: tr('checkin_title'),
      speakOnOpen: _question,
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: _answer == 'not_good'
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SpeakableText((prefs.getBool('hasFamilyLink') ?? false) ? tr('checkin_thanks_bad') : tr('checkin_thanks_bad_nofamily'),
                      style: Theme.of(context).textTheme.headlineSmall),
                  const Spacer(),
                  BigTile(icon: Icons.call_rounded, label: tr('call_family'), color: SaathiColors.good, onTap: () {
                    Navigator.of(context).pop();
                    openPage(context, const CallFamilyScreen());
                  }),
                  const SizedBox(height: 16),
                  BigTile(icon: Icons.home_rounded, label: tr('home'), color: SaathiColors.teal, onTap: () => Navigator.of(context).pop()),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SpeakableText(_question, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  const SpeakingWave(),
                  const Spacer(),
                  SizedBox(
                    height: 150,
                    child: BigTile(icon: Icons.sentiment_very_satisfied_rounded, label: tr('feel_good'), color: SaathiColors.good, onTap: () => _record('good')),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 150,
                    child: BigTile(icon: Icons.sentiment_dissatisfied_rounded, label: tr('feel_not_good'), color: SaathiColors.warm, onTap: () => _record('not_good')),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
      ),
    );
  }
}
