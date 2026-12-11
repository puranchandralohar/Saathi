import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/prefs.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../push.dart';
import '../reminders/edit_reminder_screen.dart';
import '../reminders/reminder_model.dart';
import '../settings/settings_screen.dart';

final familyVersion = NotifierProvider<_FV, int>(_FV.new);

class _FV extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final seniorsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(familyVersion);
  final res = await Api.call('GET', '/family/seniors');
  return (res['seniors'] as List).cast<Map<String, dynamic>>();
});

/// Caregiver home: linked family members, and a button to link a new one.
class FamilyHomeScreen extends ConsumerWidget {
  const FamilyHomeScreen({super.key});

  Future<void> _link(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('enter_code')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 40, letterSpacing: 8, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(tr('enter_code_help'), style: const TextStyle(fontSize: 18)),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(tr('ok'))),
        ],
      ),
    );
    if (code == null || code.length != 6 || !context.mounted) return;
    try {
      final res = await Api.call('POST', '/pairing/claim', body: {'code': code});
      ref.read(familyVersion.notifier).bump();
      if (context.mounted) tellUser(context, tr('link_success', {'name': '${res['seniorName']}'}));
    } on OfflineException {
      if (context.mounted) tellUser(context, tr('no_internet').split('.').first);
    } on ApiException catch (e) {
      if (context.mounted) tellUser(context, e.code == 'too_many_attempts' ? tr('too_many_attempts') : tr('code_wrong'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seniors = ref.watch(seniorsProvider);
    return SaathiPage(
      title: tr('family_title'),
      showBack: false,
      actions: [LabeledIconButton(icon: Icons.settings_rounded, label: tr('settings'), onTap: () => openPage(context, const SettingsScreen()))],
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!pushAvailable) Card(color: SaathiColors.warmLight, child: Padding(padding: const EdgeInsets.all(14), child: Text(tr('push_not_setup'), style: const TextStyle(color: Colors.black87, fontSize: 18)))),
          seniors.when(
            loading: () => const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Column(children: [
              SpeakableText(e is OfflineException ? tr('no_internet').split('.').first : tr('server_busy')),
              FilledButton(onPressed: () => ref.read(familyVersion.notifier).bump(), child: Text(tr('retry'))),
            ]),
            data: (list) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (list.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: SpeakableText(tr('no_seniors'))),
                for (final s in list) ...[
                  BigTile(
                    icon: Icons.elderly_rounded,
                    label: '${s['name']}'.isEmpty ? '—' : '${s['name']}',
                    color: SaathiColors.teal,
                    horizontal: true,
                    onTap: () => openPage(context, SeniorStatusScreen(seniorId: s['id'] as String, name: '${s['name']}')),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          BigTile(icon: Icons.link_rounded, label: tr('link_parent'), color: SaathiColors.warm, horizontal: true, onTap: () => _link(context, ref)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: () => ref.read(familyVersion.notifier).bump(), icon: const Icon(Icons.refresh_rounded), label: Text(tr('refresh'))),
        ],
      ),
    );
  }
}

/// What the senior agreed to share, for today.
class SeniorStatusScreen extends StatefulWidget {
  final String seniorId;
  final String name;
  const SeniorStatusScreen({super.key, required this.seniorId, required this.name});
  @override
  State<SeniorStatusScreen> createState() => _SeniorStatusScreenState();
}

class _SeniorStatusScreenState extends State<SeniorStatusScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await Api.call('GET', '/family/seniors/${widget.seniorId}/today');
      if (mounted) setState(() => _data = d);
    } on OfflineException {
      if (mounted) setState(() => _error = tr('no_internet').split('.').first);
    } catch (_) {
      if (mounted) setState(() => _error = tr('server_busy'));
    }
  }

  Future<void> _saveReminder(Reminder r) async {
    await Api.call('PUT', '/family/seniors/${widget.seniorId}/reminders/${r.id}', body: r.toJson());
    await _load();
  }

  Future<void> _deleteReminder(Reminder r) async {
    await Api.call('DELETE', '/family/seniors/${widget.seniorId}/reminders/${r.id}');
    await _load();
  }

  Widget _row(IconData icon, String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 34, color: color ?? SaathiColors.teal),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final text = Theme.of(context).textTheme;
    return SaathiPage(
      title: widget.name,
      actions: [LabeledIconButton(icon: Icons.refresh_rounded, label: tr('refresh'), onTap: _load)],
      body: _error != null
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!, style: text.titleMedium), FilledButton(onPressed: _load, child: Text(tr('retry')))]))
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [
                            _row(Icons.access_time_rounded, tr('last_active'), timeAgo((d['lastActiveAt'] as num?)?.toInt())),
                            if (d['battery'] != null)
                              _row(Icons.battery_std_rounded, tr('battery'),
                                  '${d['battery']['level'] ?? '-'}%${d['battery']['charging'] == true ? ' (${tr('charging')})' : ''}',
                                  color: ((d['battery']['level'] ?? 100) as num) < 20 ? SaathiColors.sos : null)
                            else
                              _row(Icons.battery_std_rounded, tr('battery'), tr('not_shared'), color: Colors.grey),
                            if ((d['consent'] as Map)['checkin'] == true)
                              _row(
                                Icons.favorite_rounded,
                                tr('checkin_today'),
                                d['checkin'] == null ? tr('not_checked_in') : (d['checkin']['mood'] == 'good' ? tr('mood_good') : tr('mood_not_good')),
                                color: d['checkin'] == null ? SaathiColors.caution : (d['checkin']['mood'] == 'good' ? SaathiColors.good : SaathiColors.sos),
                              )
                            else
                              _row(Icons.favorite_rounded, tr('checkin_today'), tr('not_shared'), color: Colors.grey),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(tr('medicines_today'), style: text.headlineSmall),
                      if (d['reminders'] == null)
                        Padding(padding: const EdgeInsets.all(8), child: Text(tr('not_shared'), style: text.bodyMedium))
                      else
                        ..._remindersSection(d),
                      const SizedBox(height: 16),
                      if ((d['alerts'] as List).isNotEmpty) ...[
                        Text(tr('recent_alerts'), style: text.headlineSmall),
                        for (final a in (d['alerts'] as List).cast<Map<String, dynamic>>())
                          Card(
                            color: a['type'] == 'sos' ? const Color(0xFFFFE5E5) : null,
                            child: ListTile(
                              leading: Icon(a['type'] == 'sos' ? Icons.sos_rounded : Icons.warning_rounded, color: SaathiColors.sos, size: 36),
                              title: Text(tr('alert_${a['type']}')),
                              subtitle: Text('${timeAgo((a['at'] as num).toInt())}${(a['detail'] ?? '') != '' ? ' • ${a['detail']}' : ''}'),
                              trailing: (a['map'] ?? '') != ''
                                  ? LabeledIconButton(icon: Icons.map_rounded, label: tr('open_map'), onTap: () => launchUrl(Uri.parse(a['map'] as String), mode: LaunchMode.externalApplication))
                                  : null,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
    );
  }

  List<Widget> _remindersSection(Map<String, dynamic> d) {
    final reminders = (d['reminders'] as List).cast<Map<String, dynamic>>().map((j) => Reminder.fromJson(j)).toList();
    final doses = (d['doses'] as List? ?? []).cast<Map<String, dynamic>>();
    final canEdit = (d['consent'] as Map)['familyEdit'] == true;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    final items = <Widget>[];
    for (final r in reminders) {
      final today = r.occurrencesBetween(start, end);
      String status = '';
      Color color = Colors.grey;
      for (final t in today) {
        final dose = doses.where((x) => x['reminderId'] == r.id && x['scheduledAt'] == t.millisecondsSinceEpoch).firstOrNull;
        final st = dose?['status'] as String?;
        status = switch (st) { 'taken' => tr('status_taken'), 'missed' => tr('status_missed'), 'snoozed' => tr('status_snoozed'), _ => tr('status_pending') };
        color = switch (st) { 'taken' => SaathiColors.good, 'missed' => SaathiColors.sos, 'snoozed' => SaathiColors.caution, _ => Colors.grey };
      }
      items.add(Card(
        child: ListTile(
          title: Text(r.title),
          subtitle: Text(status.isEmpty ? r.describe() : '${r.describe()}\n$status', style: TextStyle(color: status.isEmpty ? null : color)),
          trailing: canEdit
              ? LabeledIconButton(
                  icon: Icons.edit_rounded,
                  label: tr('edit'),
                  onTap: () => openPage(context, EditReminderScreen(existing: r, onSave: _saveReminder, onDelete: _deleteReminder)),
                )
              : null,
          leading: today.isEmpty ? const Icon(Icons.event_rounded, size: 32) : Icon(Icons.circle, color: color, size: 22),
        ),
      ));
    }
    if (canEdit) {
      items.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton.icon(
          onPressed: () => openPage(context, EditReminderScreen(onSave: _saveReminder)),
          icon: const Icon(Icons.add_alarm_rounded),
          label: Text(tr('add_reminder')),
        ),
      ));
    } else {
      items.add(Padding(padding: const EdgeInsets.all(8), child: Text(tr('not_allowed_edit'), style: const TextStyle(fontSize: 18))));
    }
    return items;
  }
}

/// Keeps "hasFamilyLink" up to date for the check-in message on the senior side.
Future<void> refreshFamilyLinkFlag() async {
  if (prefs.getString('role') != 'senior') return;
  try {
    final l = await Api.call('GET', '/pairing/links');
    await prefs.setBool('hasFamilyLink', (l['links'] as List).isNotEmpty);
  } catch (_) {}
}
