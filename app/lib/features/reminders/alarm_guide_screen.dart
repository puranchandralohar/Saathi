import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/native.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'scheduler.dart';

/// Step-by-step help so alarms ring on time, including on Xiaomi / Oppo / Vivo / Realme phones
/// that kill background apps. Each step shows Done or "Tap to fix".
class AlarmGuideScreen extends StatefulWidget {
  const AlarmGuideScreen({super.key});
  @override
  State<AlarmGuideScreen> createState() => _AlarmGuideScreenState();
}

class _AlarmGuideScreenState extends State<AlarmGuideScreen> with WidgetsBindingObserver {
  bool _notif = false, _exact = false, _battery = false, _fullScreen = false;
  bool _needsAutostart = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final notif = await Permission.notification.isGranted;
    final exact = await Scheduler.canExact();
    final battery = await Native.isIgnoringBatteryOptimizations();
    final fullScreen = await Native.canUseFullScreenIntent();
    final maker = await Native.manufacturer();
    if (!mounted) return;
    setState(() {
      _notif = notif;
      _exact = exact;
      _battery = battery;
      _fullScreen = fullScreen;
      _needsAutostart = ['xiaomi', 'redmi', 'poco', 'oppo', 'vivo', 'realme', 'oneplus', 'iqoo', 'huawei', 'honor', 'asus', 'letv', 'meizu'].any(maker.contains);
    });
  }

  Widget _step(int n, String label, bool ok, Future<void> Function() fix, {String? help}) {
    final color = ok ? SaathiColors.good : SaathiColors.caution;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: ok ? () => Voice.say(label) : () async {
          await fix();
          await Future.delayed(const Duration(milliseconds: 500));
          _refresh();
        },
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(radius: 26, backgroundColor: color, child: Text('$n', style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w800))),
                  const SizedBox(width: 16),
                  Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(ok ? Icons.check_circle_rounded : Icons.touch_app_rounded, color: color, size: 32),
                  const SizedBox(width: 8),
                  Text(ok ? tr('step_ok') : tr('step_todo'), style: TextStyle(fontSize: 22, color: color, fontWeight: FontWeight.w800)),
                ],
              ),
              if (help != null) ...[const SizedBox(height: 8), Text(help, style: Theme.of(context).textTheme.bodyMedium)],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var n = 0;
    return SaathiPage(
      title: tr('alarm_setup_title'),
      speakOnOpen: tr('alarm_setup_intro'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SpeakableText(tr('alarm_setup_intro')),
          const SizedBox(height: 8),
          _step(++n, tr('step_notifications'), _notif, () async {
            final r = await Permission.notification.request();
            if (r.isPermanentlyDenied) await openAppSettings();
          }),
          _step(++n, tr('step_exact'), _exact, () async {
            await _android?.requestExactAlarmsPermission();
          }),
          _step(++n, tr('step_fullscreen'), _fullScreen, () async {
            await _android?.requestFullScreenIntentPermission();
          }),
          _step(++n, tr('step_battery'), _battery, () async {
            await Native.requestIgnoreBatteryOptimizations();
          }),
          if (_needsAutostart)
            _step(++n, tr('step_autostart'), false, () async {
              if (!await Native.openAutoStartSettings()) await Native.openAppSettings();
            }, help: tr('autostart_help')),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
              await Scheduler.scheduleTestAlarm();
              if (context.mounted) tellUser(context, tr('test_alarm_set'));
            },
            icon: const Icon(Icons.alarm_on_rounded, size: 32),
            label: Text(tr('test_alarm')),
          ),
        ],
      ),
    );
  }
}
