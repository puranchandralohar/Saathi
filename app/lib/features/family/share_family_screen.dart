import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Senior side: clear consent screen, then a 6-digit pairing code, and the list of linked family.
class ShareFamilyScreen extends ConsumerStatefulWidget {
  const ShareFamilyScreen({super.key});
  @override
  ConsumerState<ShareFamilyScreen> createState() => _ShareFamilyScreenState();
}

class _ShareFamilyScreenState extends ConsumerState<ShareFamilyScreen> {
  bool _loading = true;
  bool _offline = false;
  bool _meds = true, _checkin = true, _battery = true, _location = true, _edit = true;
  String? _code;
  List<Map<String, dynamic>> _links = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _offline = false;
    });
    try {
      final c = await Api.call('GET', '/consent');
      final l = await Api.call('GET', '/pairing/links');
      _links = (l['links'] as List).cast<Map<String, dynamic>>();
      await prefs.setBool('hasFamilyLink', _links.isNotEmpty);
      final anySet = c.values.any((v) => v == true);
      if (anySet) {
        _meds = c['medicines'] == true;
        _checkin = c['checkin'] == true;
        _battery = c['battery'] == true;
        _location = c['sosLocation'] == true;
        _edit = c['familyEdit'] == true;
      }
    } catch (_) {
      _offline = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<bool> _saveConsent() async {
    try {
      await Api.call('PUT', '/consent', body: {
        'medicines': _meds,
        'checkin': _checkin,
        'battery': _battery,
        'sosLocation': _location,
        'familyEdit': _edit && _meds,
      });
      return true;
    } catch (_) {
      if (mounted) tellUser(context, tr('need_internet_share'));
      return false;
    }
  }

  Future<void> _getCode() async {
    if (!await _saveConsent()) return;
    try {
      final res = await Api.call('POST', '/pairing/code');
      final code = res['code'] as String;
      setState(() => _code = code);
      // Read the digits one by one so they are easy to repeat.
      await Voice.say('${tr('your_code')}: ${code.split('').join(', ')}. ${tr('code_expires')}');
    } catch (_) {
      if (mounted) tellUser(context, tr('need_internet_share'));
    }
  }

  Future<void> _unlink(Map<String, dynamic> l) async {
    if (!await confirmDialog(context, tr('unlink_confirm', {'name': '${l['name']}'}))) return;
    try {
      await Api.call('DELETE', '/pairing/links/${l['id']}');
      await _load();
    } catch (_) {
      if (mounted) tellUser(context, tr('need_internet_share'));
    }
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged, IconData icon) => Card(
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          secondary: Icon(icon, size: 36, color: SaathiColors.teal),
          title: Text(label),
          value: value,
          onChanged: (v) => setState(() => onChanged(v)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SaathiPage(
      title: tr('share_family_title'),
      speakOnOpen: '${tr('share_family_title')}. ${tr('consent_intro')} ${tr('consent_never')}',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _offline
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(children: [
                    SpeakableText(tr('need_internet_share')),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _load, child: Text(tr('retry'))),
                  ]),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_code != null) ...[
                      Card(
                        color: SaathiColors.tealLight,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(children: [
                            Text(tr('your_code'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, color: Colors.black87, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            SelectableText(
                              '${_code!.substring(0, 3)} ${_code!.substring(3)}',
                              style: const TextStyle(fontSize: 64, letterSpacing: 6, fontWeight: FontWeight.w900, color: SaathiColors.teal),
                            ),
                            Text(tr('code_expires'), style: const TextStyle(fontSize: 18, color: Colors.black54)),
                            LabeledIconButton(
                              icon: Icons.volume_up_rounded,
                              label: tr('listen'),
                              onTap: () => Voice.say(_code!.split('').join(', ')),
                            ),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    SpeakableText(tr('consent_intro'), style: text.titleMedium),
                    _toggle(tr('consent_meds'), _meds, (v) => _meds = v, Icons.medication_rounded),
                    _toggle(tr('consent_checkin'), _checkin, (v) => _checkin = v, Icons.favorite_rounded),
                    _toggle(tr('consent_battery'), _battery, (v) => _battery = v, Icons.battery_std_rounded),
                    _toggle(tr('consent_location'), _location, (v) => _location = v, Icons.location_on_rounded),
                    if (_meds) _toggle(tr('consent_edit'), _edit, (v) => _edit = v, Icons.edit_calendar_rounded),
                    const SizedBox(height: 8),
                    Card(
                      color: SaathiColors.warmLight,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(children: [
                          const Icon(Icons.lock_rounded, color: SaathiColors.warm, size: 36),
                          const SizedBox(width: 12),
                          Expanded(child: Text(tr('consent_never'), style: const TextStyle(fontSize: 20, color: Colors.black87, fontWeight: FontWeight.w600))),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _getCode,
                      icon: const Icon(Icons.pin_rounded, size: 32),
                      label: Text(tr('agree_get_code')),
                    ),
                    if (_links.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () async {
                          if (await _saveConsent() && context.mounted) tellUser(context, tr('choices_saved'));
                        },
                        child: Text(tr('save_choices')),
                      ),
                      const SizedBox(height: 24),
                      Text(tr('linked_family'), style: text.titleLarge),
                      for (final l in _links)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.person_rounded, size: 40),
                            title: Text('${l['name']}'.isEmpty ? '—' : '${l['name']}'),
                            trailing: LabeledIconButton(icon: Icons.link_off_rounded, label: tr('unlink'), color: SaathiColors.sos, onTap: () => _unlink(l)),
                          ),
                        ),
                    ],
                  ],
                ),
    );
  }
}
