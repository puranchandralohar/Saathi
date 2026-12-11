import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'edit_reminder_screen.dart';
import 'reminder_model.dart';
import 'reminder_repo.dart';
import 'scheduler.dart';
import 'voice_parser.dart';

/// Bumped whenever reminders change so lists and the home card refresh.
final remindersVersion = NotifierProvider<_Version, int>(_Version.new);

class _Version extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// Call after any local change: reschedule alarms, sync to server, refresh UI.
Future<void> remindersChanged(WidgetRef ref) async {
  await Scheduler.rescheduleAll();
  ref.read(remindersVersion.notifier).bump();
  ReminderRepo.sync();
}

final todayProvider = FutureProvider.autoDispose((ref) {
  ref.watch(remindersVersion);
  return ReminderRepo.today();
});

final allRemindersProvider = FutureProvider.autoDispose((ref) {
  ref.watch(remindersVersion);
  return ReminderRepo.all();
});

class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(allRemindersProvider);
    final today = ref.watch(todayProvider);
    return SaathiPage(
      title: tr('reminders_title'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: BigTile(
                  icon: Icons.add_alarm_rounded,
                  label: tr('add_reminder'),
                  color: Theme.of(context).colorScheme.primary,
                  onTap: () => openPage(context, const EditReminderScreen()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BigTile(
                  icon: Icons.mic_rounded,
                  label: tr('add_by_voice'),
                  color: SaathiColors.warm,
                  onTap: () => showVoiceReminder(context, ref),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          today.when(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('today'), style: Theme.of(context).textTheme.headlineSmall),
                          for (final i in items)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(width: 120, child: Text(formatTime(i.at.hour, i.at.minute), style: Theme.of(context).textTheme.titleMedium)),
                                  Expanded(child: Text(i.reminder.title, style: Theme.of(context).textTheme.bodyLarge)),
                                  _StatusChip(i.status, i.at),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 8),
          all.when(
            data: (list) => list.isEmpty
                ? Padding(padding: const EdgeInsets.all(24), child: SpeakableText(tr('no_reminders')))
                : Column(
                    children: [
                      for (final r in list)
                        Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            leading: Icon(_kindIcon(r.kind), size: 40, color: Theme.of(context).colorScheme.primary),
                            title: Text(r.title),
                            subtitle: Text(r.describe()),
                            trailing: LabeledIconButton(icon: Icons.edit_rounded, label: tr('edit'), onTap: () => openPage(context, EditReminderScreen(existing: r))),
                            onTap: () => Voice.say('${r.title}. ${r.describe()}'),
                          ),
                        ),
                    ],
                  ),
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())),
            error: (e, _) => Text(tr('something_wrong')),
          ),
        ],
      ),
    );
  }
}

IconData _kindIcon(String kind) => switch (kind) {
      'medicine' => Icons.medication_rounded,
      'appointment' => Icons.event_rounded,
      _ => Icons.self_improvement_rounded,
    };

class _StatusChip extends StatelessWidget {
  final String? status;
  final DateTime at;
  const _StatusChip(this.status, this.at);

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (status) {
      'taken' => (tr('status_taken'), SaathiColors.good, Icons.check_circle_rounded),
      'missed' => (tr('status_missed'), SaathiColors.sos, Icons.cancel_rounded),
      'snoozed' => (tr('status_snoozed'), SaathiColors.caution, Icons.snooze_rounded),
      _ => (tr('status_pending'), Colors.grey.shade600, Icons.schedule_rounded),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 28),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(fontSize: 18, color: color, fontWeight: FontWeight.w700)),
    ]);
  }
}

/// Bottom sheet: hold to speak a reminder, then confirm.
Future<void> showVoiceReminder(BuildContext context, WidgetRef ref) async {
  Voice.say(tr('voice_reminder_hint'));
  final heard = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _VoiceSheet(),
  );
  if (heard == null || heard.trim().isEmpty || !context.mounted) return;
  final p = parseReminder(heard);
  final base = ReminderRepo.newReminder(
    title: p.title,
    kind: p.kind,
    time: p.hasTime ? p.time : '09:00',
    days: '1234567',
    onceDate: p.daily || p.date == null ? null : dateKeyOf(p.date!),
  );
  if (!p.hasTime || p.title.isEmpty) {
    Voice.say(tr('voice_not_understood'));
    await openPage(context, EditReminderScreen(existing: base, isNew: true));
    return;
  }
  final when = base.describe();
  final ok = await confirmDialog(context, tr('voice_confirm', {'title': p.title, 'when': when}), yes: tr('save'), no: tr('edit'));
  if (!context.mounted) return;
  if (ok) {
    await ReminderRepo.save(base);
    await remindersChanged(ref);
    if (context.mounted) tellUser(context, tr('reminder_saved'));
  } else {
    await openPage(context, EditReminderScreen(existing: base, isNew: true));
  }
}

String dateKeyOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet();
  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  bool _listening = false;
  String _text = '';

  Future<void> _start() async {
    setState(() {
      _listening = true;
      _text = '';
    });
    final ok = await SpeechInput.start((t, _) {
      if (mounted) setState(() => _text = t);
    });
    if (!ok && mounted) {
      setState(() => _listening = false);
      tellUser(context, tr('speech_unavailable'));
    }
  }

  Future<void> _stop() async {
    if (!_listening) return;
    await Future.delayed(const Duration(milliseconds: 600)); // let the last words arrive
    await SpeechInput.stop();
    if (!mounted) return;
    setState(() => _listening = false);
    if (_text.trim().isEmpty) {
      Voice.say(tr('didnt_hear'));
    } else {
      Navigator.pop(context, _text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('voice_reminder_hint'), style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          PulsingMic(active: _listening, onStart: _start, onStop: _stop, label: _listening ? tr('listening') : tr('hold_to_talk'), size: 130),
          const SizedBox(height: 12),
          Text(_text, style: Theme.of(context).textTheme.bodyLarge, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
