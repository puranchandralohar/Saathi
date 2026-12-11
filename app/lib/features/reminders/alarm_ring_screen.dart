import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'reminder_model.dart';
import 'reminder_repo.dart';
import 'reminders_screen.dart';
import 'scheduler.dart';

/// Full-screen alarm: says the reminder aloud every few seconds until Taken or Later is pressed.
class AlarmRingScreen extends ConsumerStatefulWidget {
  final Reminder reminder;
  final DateTime at;
  const AlarmRingScreen({super.key, required this.reminder, required this.at});

  @override
  ConsumerState<AlarmRingScreen> createState() => _AlarmRingScreenState();
}

class _AlarmRingScreenState extends ConsumerState<AlarmRingScreen> {
  Timer? _repeat;
  bool _done = false;

  String get _message => tr('time_for', {'title': widget.reminder.title});

  @override
  void initState() {
    super.initState();
    // The notification sound stops; the spoken message takes over while this screen is open.
    Scheduler.dismissShown(widget.reminder, widget.at);
    _speak();
    _repeat = Timer.periodic(const Duration(seconds: 12), (_) => _speak());
  }

  void _speak() {
    if (_done) return;
    HapticFeedback.heavyImpact();
    Voice.say(_message);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  Future<void> _taken() async {
    _repeat?.cancel();
    setState(() => _done = true);
    HapticFeedback.mediumImpact();
    await ReminderRepo.setDose(widget.reminder.id, widget.at, 'taken', title: widget.reminder.title);
    await Scheduler.cancelOccurrence(widget.reminder, widget.at);
    ref.read(remindersVersion.notifier).bump();
    await Voice.say(tr('marked_taken'));
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _later() async {
    _repeat?.cancel();
    _done = true;
    await ReminderRepo.setDose(widget.reminder.id, widget.at, 'snoozed', title: widget.reminder.title);
    ref.read(remindersVersion.notifier).bump();
    await Voice.say(tr('will_remind_10'));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reminder;
    final doneLabel = r.isMedicine ? tr('taken') : tr('done_task');
    return PopScope(
      canPop: _done,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _later();
      },
      child: Scaffold(
        backgroundColor: SaathiColors.tealLight,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _done
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        reduceMotion(context)
                            ? const Icon(Icons.check_circle_rounded, size: 200, color: SaathiColors.good)
                            : Lottie.asset('assets/lottie/check.json', width: 220, height: 220, repeat: false),
                        const SizedBox(height: 16),
                        Text(tr('marked_taken'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Colors.black87), textAlign: TextAlign.center),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      Icon(r.isMedicine ? Icons.medication_rounded : Icons.alarm_rounded, size: 110, color: SaathiColors.teal),
                      const SizedBox(height: 12),
                      Text(formatTime(widget.at.hour, widget.at.minute),
                          textAlign: TextAlign.center, style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: Colors.black87)),
                      const SizedBox(height: 8),
                      Text(_message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Colors.black87, height: 1.25)),
                      const SizedBox(height: 8),
                      const SpeakingWave(color: SaathiColors.teal),
                      const Spacer(),
                      SizedBox(
                        height: 120,
                        child: FilledButton.icon(
                          onPressed: _taken,
                          style: FilledButton.styleFrom(backgroundColor: SaathiColors.good, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
                          icon: const Icon(Icons.check_rounded, size: 56),
                          label: Text(doneLabel, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 96,
                        child: OutlinedButton.icon(
                          onPressed: _later,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.black87,
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: SaathiColors.teal, width: 3),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                          ),
                          icon: const Icon(Icons.snooze_rounded, size: 44),
                          label: Text('${tr('later')} (10 min)', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
