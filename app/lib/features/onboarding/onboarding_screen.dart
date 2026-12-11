import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/native.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../push.dart';
import '../reminders/scheduler.dart';

/// First run: language → who uses the phone → name → permissions one at a time → done.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _PermStep {
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Future<void> Function() request;
  _PermStep(this.icon, this.color, this.title, this.body, this.request);
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _page = 0; // 0 language, 1 role, 2 name, 3.. permissions, last = done
  final _name = TextEditingController();
  int _permIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Voice.say(tr('choose_language')));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<_PermStep> get _perms {
    final senior = ref.read(settingsProvider).isSenior;
    final android = notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return [
      _PermStep(Icons.notifications_active_rounded, SaathiColors.warm, tr('perm_notif_title'), senior ? tr('perm_notif_body') : tr('perm_notif_body_family'), () async {
        await Permission.notification.request();
        if (senior && !await Scheduler.canExact()) await android?.requestExactAlarmsPermission();
      }),
      if (senior) ...[
        _PermStep(Icons.mic_rounded, SaathiColors.teal, tr('perm_mic_title'), tr('perm_mic_body'), () async {
          await Permission.microphone.request();
        }),
        _PermStep(Icons.location_on_rounded, Colors.indigo, tr('perm_loc_title'), tr('perm_loc_body'), () async {
          await Permission.locationWhenInUse.request();
        }),
        _PermStep(Icons.sos_rounded, SaathiColors.sos, tr('perm_phone_title'), tr('perm_phone_body'), () async {
          await [Permission.phone, Permission.sms].request();
        }),
        _PermStep(Icons.battery_charging_full_rounded, SaathiColors.good, tr('perm_battery_title'), tr('perm_battery_body'), () async {
          await Native.requestIgnoreBatteryOptimizations();
        }),
      ],
    ];
  }

  void _go(int page) {
    setState(() => _page = page);
    final say = switch (page) {
      1 => tr('who_uses'),
      2 => tr('your_name'),
      3 => '${_perms[_permIndex].title}. ${_perms[_permIndex].body}',
      _ => tr('all_set'),
    };
    Voice.say(say);
  }

  Future<void> _nextPerm() async {
    if (_permIndex + 1 < _perms.length) {
      setState(() => _permIndex++);
      Voice.say('${_perms[_permIndex].title}. ${_perms[_permIndex].body}');
    } else {
      _go(4);
    }
  }

  Future<void> _finish() async {
    final n = ref.read(settingsProvider.notifier);
    await n.setOnboarded(true);
    // Register with the server in the background; works later if offline now.
    Api.ensureRegistered().then((_) => initPush());
    await Scheduler.rescheduleAll();
    if (ref.read(settingsProvider).isSenior) await Scheduler.startPeriodicJob();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = ref.read(settingsProvider.notifier);
    ref.watch(settingsProvider);

    Widget body;
    switch (_page) {
      case 0:
        body = ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Choose your language / अपनी भाषा चुनें', style: text.headlineSmall),
            const SizedBox(height: 16),
            for (final l in supportedLanguages) ...[
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () async {
                    await n.setLang(l);
                    _go(1);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 34,
                        backgroundColor: SaathiColors.teal,
                        child: Text(languageInfo[l]!.$2, style: const TextStyle(fontSize: 34, color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 20),
                      Text(languageInfo[l]!.$1, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      case 1:
        body = ListView(
          padding: const EdgeInsets.all(20),
          children: [
            SpeakableText(tr('who_uses'), style: text.headlineSmall),
            const SizedBox(height: 20),
            BigTile(icon: Icons.elderly_rounded, label: tr('role_senior'), subtitle: tr('role_senior_desc'), color: SaathiColors.teal, horizontal: true, onTap: () async {
              await n.setRole('senior');
              _go(2);
            }),
            const SizedBox(height: 16),
            BigTile(icon: Icons.family_restroom_rounded, label: tr('role_family'), subtitle: tr('role_family_desc'), color: SaathiColors.warm, horizontal: true, onTap: () async {
              await n.setRole('family');
              _go(2);
            }),
          ],
        );
      case 2:
        body = ListView(
          padding: const EdgeInsets.all(20),
          children: [
            SpeakableText(tr('your_name'), style: text.headlineSmall),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(fontSize: 28),
              decoration: InputDecoration(hintText: tr('name_hint')),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () async {
                await n.setName(_name.text);
                _permIndex = 0;
                _go(3);
              },
              child: Text(tr('next')),
            ),
          ],
        );
      case 3:
        final p = _perms[_permIndex];
        body = Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${_permIndex + 1} / ${_perms.length}', textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: 16),
              // The "picture" for this permission.
              Center(
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(color: p.color.withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: Icon(p.icon, size: 100, color: p.color),
                ),
              ),
              const SizedBox(height: 24),
              Text(p.title, textAlign: TextAlign.center, style: text.headlineSmall),
              const SizedBox(height: 12),
              SpeakableText(p.body),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  await p.request();
                  await _nextPerm();
                },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(80)),
                child: Text(tr('allow')),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _nextPerm, child: Text(tr('skip'))),
            ],
          ),
        );
      default:
        body = Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Icon(Icons.celebration_rounded, size: 120, color: SaathiColors.warm),
              const SizedBox(height: 16),
              Text(tr('all_set'), textAlign: TextAlign.center, style: text.headlineMedium),
              const Spacer(),
              FilledButton(
                onPressed: _finish,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(80)),
                child: Text(tr('start')),
              ),
            ],
          ),
        );
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(children: [
          if (_page > 0)
            LabeledIconButton(
              icon: Icons.arrow_back_rounded,
              label: tr('back'),
              onTap: () {
                if (_page == 3 && _permIndex > 0) {
                  setState(() => _permIndex--);
                } else {
                  setState(() => _page = _page - 1);
                }
              },
            ),
          const SizedBox(width: 8),
          Text(tr('app_name')),
        ]),
        actions: [
          LabeledIconButton(
            icon: Icons.volume_up_rounded,
            label: tr('listen'),
            onTap: () => Voice.say(switch (_page) {
              0 => tr('choose_language'),
              1 => tr('who_uses'),
              2 => tr('your_name'),
              3 => '${_perms[_permIndex].title}. ${_perms[_permIndex].body}',
              _ => tr('all_set'),
            }),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 300),
          child: KeyedSubtree(key: ValueKey('$_page-$_permIndex'), child: body),
        ),
      ),
    );
  }
}
