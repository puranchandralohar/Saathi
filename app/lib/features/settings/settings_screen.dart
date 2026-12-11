import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/db.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../contacts/contacts.dart';
import '../family/share_family_screen.dart';
import '../reminders/alarm_guide_screen.dart';
import '../reminders/scheduler.dart';

/// Four groups only, to keep each screen simple.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return SaathiPage(
      title: tr('settings'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BigTile(icon: Icons.text_fields_rounded, label: tr('display_settings'), color: SaathiColors.teal, horizontal: true, onTap: () => openPage(context, const DisplaySettingsScreen())),
          const SizedBox(height: 14),
          BigTile(icon: Icons.family_restroom_rounded, label: tr('family_privacy'), color: SaathiColors.warm, horizontal: true, onTap: () => openPage(context, const PrivacySettingsScreen())),
          if (s.isSenior) ...[
            const SizedBox(height: 14),
            BigTile(icon: Icons.alarm_on_rounded, label: tr('phone_setup'), color: SaathiColors.good, horizontal: true, onTap: () => openPage(context, const AlarmGuideScreen())),
            const SizedBox(height: 14),
            BigTile(icon: Icons.contact_phone_rounded, label: tr('emergency_contacts'), color: Colors.indigo, horizontal: true, onTap: () => openPage(context, const ManageContactsScreen())),
          ],
        ],
      ),
    );
  }
}

class DisplaySettingsScreen extends ConsumerWidget {
  const DisplaySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final text = Theme.of(context).textTheme;

    Widget choice<T>(String label, T value, T current, ValueChanged<T> onPick) => ChoiceChip(
          label: Padding(padding: const EdgeInsets.all(8), child: Text(label, style: const TextStyle(fontSize: 20))),
          selected: value == current,
          onSelected: (_) => onPick(value),
        );

    return SaathiPage(
      title: tr('display_settings'),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(tr('language'), style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final l in supportedLanguages)
              choice(languageInfo[l]!.$1, l, s.lang, (v) async {
                await n.setLang(v);
                await Api.updateProfile();
                await Scheduler.init(); // channel names in the new language
                await Scheduler.rescheduleAll();
                Voice.say(tr('language'));
              }),
          ]),
          const SizedBox(height: 24),
          Text(tr('text_size'), style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            choice(tr('size_normal'), 0, s.textSize, n.setTextSize),
            choice(tr('size_large'), 1, s.textSize, n.setTextSize),
            choice(tr('size_xl'), 2, s.textSize, n.setTextSize),
          ]),
          const SizedBox(height: 24),
          Text(tr('theme'), style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            choice(tr('theme_system'), 'system', s.themeMode, n.setThemeMode),
            choice(tr('theme_light'), 'light', s.themeMode, n.setThemeMode),
            choice(tr('theme_dark'), 'dark', s.themeMode, n.setThemeMode),
          ]),
          const SizedBox(height: 24),
          SwitchListTile(value: s.speakTitles, onChanged: n.setSpeakTitles, title: Text(tr('speak_titles'))),
          if (s.isSenior) ...[
            const SizedBox(height: 16),
            Text(tr('checkin_time'), style: text.titleLarge),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.access_time_rounded, size: 32),
              label: Text(TimeOfDay(hour: s.checkinHour, minute: 0).format(context), style: const TextStyle(fontSize: 26)),
              onPressed: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.checkinHour, minute: 0));
                if (t == null) return;
                await n.setCheckinHour(t.hour);
                await Scheduler.rescheduleAll();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return SaathiPage(
      title: tr('family_privacy'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (s.isSenior) ...[
            BigTile(icon: Icons.share_rounded, label: tr('share_family_title'), color: SaathiColors.teal, horizontal: true, onTap: () => openPage(context, const ShareFamilyScreen())),
            const SizedBox(height: 14),
          ],
          BigTile(icon: Icons.policy_rounded, label: tr('privacy_policy'), color: Colors.blueGrey, horizontal: true, onTap: () => openPage(context, const PrivacyPolicyScreen())),
          const SizedBox(height: 14),
          BigTile(
            icon: Icons.delete_forever_rounded,
            label: tr('delete_data'),
            color: SaathiColors.sos,
            horizontal: true,
            onTap: () async {
              if (!await confirmDialog(context, tr('delete_data_confirm'), yes: tr('delete'), no: tr('cancel'))) return;
              try {
                await Api.deleteServerData();
              } on OfflineException {
                if (context.mounted) tellUser(context, tr('no_internet'));
                return;
              } catch (_) {}
              await AppDb.wipe();
              await notifications.cancelAll();
              await ref.read(settingsProvider.notifier).resetAll();
              Voice.say(tr('data_deleted'));
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
        ],
      ),
    );
  }
}

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SaathiPage(
      title: tr('privacy_policy'),
      body: FutureBuilder<String>(
        future: rootBundle.loadString('assets/privacy_policy.txt'),
        builder: (context, snap) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Text(snap.data ?? '', style: Theme.of(context).textTheme.bodyMedium),
        ),
      ),
    );
  }
}
