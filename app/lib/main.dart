import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/prefs.dart';
import 'features/push.dart';
import 'features/reminders/scheduler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initPrefs();
  await initializeDateFormatting();
  await AndroidAlarmManager.initialize();
  await Scheduler.init(onTap: onNotificationResponse);

  final s = Settings.load();
  if (s.onboarded) {
    if (s.isSenior) await Scheduler.startPeriodicJob();
    // Push needs a registered device; do it without blocking the first screen.
    initPush();
  }

  runApp(const ProviderScope(child: SaathiApp()));
}
