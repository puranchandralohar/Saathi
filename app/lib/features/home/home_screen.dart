import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../ask/ask_screen.dart';
import '../checkin/checkin_screen.dart';
import '../contacts/contacts.dart';
import '../reminders/reminder_model.dart';
import '../reminders/reminder_repo.dart';
import '../reminders/reminders_screen.dart';
import '../settings/settings_screen.dart';
import '../sos/sos_screen.dart';

final nextReminderProvider = FutureProvider.autoDispose((ref) {
  ref.watch(remindersVersion);
  return ReminderRepo.next();
});

/// Senior home: greeting, next reminder, and four giant buttons.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Timer? _minuteTimer;

  String get _greeting {
    final name = ref.read(settingsProvider).name;
    return name.isEmpty ? greetingFor(DateTime.now()) : '${greetingFor(DateTime.now())}, $name';
  }

  @override
  void initState() {
    super.initState();
    // Keep the "next reminder" card fresh.
    _minuteTimer = Timer.periodic(const Duration(minutes: 1), (_) => ref.invalidate(nextReminderProvider));
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(settingsProvider);
    final next = ref.watch(nextReminderProvider);
    final checkedIn = ref.watch(checkedInTodayProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return SaathiPage(
      title: tr('app_name'),
      speakOnOpen: _greeting,
      showBack: false,
      actions: [
        LabeledIconButton(icon: Icons.settings_rounded, label: tr('settings'), onTap: () => openPage(context, const SettingsScreen())),
      ],
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FadeSlideIn(child: Text(_greeting, style: text.headlineMedium)),
                const SizedBox(height: 8),
                next.when(
                  data: (n) => _NextCard(next: n),
                  loading: () => const SizedBox(height: 96),
                  error: (_, _) => const SizedBox.shrink(),
                ),
                if (checkedIn.value == false && DateTime.now().hour >= 5)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Card(
                      color: SaathiColors.warmLight,
                      child: ListTile(
                        leading: const Icon(Icons.favorite_rounded, color: SaathiColors.warm, size: 40),
                        title: Text(tr('checkin_prompt'), style: const TextStyle(color: Colors.black87, fontSize: 22, fontWeight: FontWeight.w700)),
                        onTap: () => openPage(context, const CheckinScreen()),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.95,
                  children: [
                    BigTile(icon: Icons.record_voice_over_rounded, label: tr('ask'), color: scheme.primary, onTap: () => openPage(context, const AskScreen())),
                    BigTile(icon: Icons.alarm_rounded, label: tr('reminders'), color: SaathiColors.warm, onTap: () => openPage(context, const RemindersScreen())),
                    BigTile(icon: Icons.call_rounded, label: tr('call_family'), color: SaathiColors.good, onTap: () => openPage(context, const CallFamilyScreen())),
                    BigTile(icon: Icons.sos_rounded, label: tr('sos'), color: SaathiColors.sos, onTap: () => openPage(context, const SosScreen())),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  final ({Reminder reminder, DateTime at})? next;
  const _NextCard({required this.next});

  @override
  Widget build(BuildContext context) {
    final n = next;
    final String line;
    if (n == null) {
      line = tr('no_more_today');
    } else {
      line = '${n.reminder.title} • ${formatTime(n.at.hour, n.at.minute)} • ${formatDay(n.at)}';
    }
    return Card(
      color: SaathiColors.tealLight,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => Voice.say('${tr('next_reminder')}: $line'),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              const Icon(Icons.notifications_active_rounded, size: 44, color: SaathiColors.teal),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('next_reminder'), style: const TextStyle(fontSize: 18, color: SaathiColors.teal, fontWeight: FontWeight.w800)),
                    Text(line, style: const TextStyle(fontSize: 24, color: Colors.black87, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              const Icon(Icons.volume_up_rounded, color: SaathiColors.teal, size: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// Subtle greeting animation (skipped when the phone asks for reduced motion).
class _FadeSlideIn extends StatelessWidget {
  final Widget child;
  const _FadeSlideIn({required this.child});

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
      child: child,
    );
  }
}
