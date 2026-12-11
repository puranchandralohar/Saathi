import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../core/api.dart';
import '../core/prefs.dart';
import 'background.dart';
import 'reminders/reminder_repo.dart';
import 'reminders/scheduler.dart';

/// False when the APK was built without google-services.json: everything else still works.
bool pushAvailable = false;

/// Called when a push is tapped; set by the app to open the right screen.
void Function(Map<String, dynamic> data)? onPushOpened;

/// Called when reminders changed because of a push (family edited them).
void Function()? onRemindersSynced;

Future<void> initPush() async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    pushAvailable = false;
    return;
  }
  pushAvailable = true;
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  final fm = FirebaseMessaging.instance;
  // getToken/onTokenRefresh are deprecated in favour of installation IDs, but the Firebase Admin SDK
  // on the server can only send to tokens today, so tokens are still the right choice.
  try {
    // ignore: deprecated_member_use
    final token = await fm.getToken();
    if (token != null) await Api.updateFcmToken(token);
  } catch (_) {}
  // ignore: deprecated_member_use
  fm.onTokenRefresh.listen(Api.updateFcmToken);

  // Foreground: FCM does not show notifications itself, so show them with the local plugin.
  FirebaseMessaging.onMessage.listen((m) async {
    if (m.data['type'] == 'sync_reminders') {
      if (await ReminderRepo.sync()) {
        await Scheduler.rescheduleAll();
        onRemindersSynced?.call();
      }
      return;
    }
    final n = m.notification;
    if (n != null && prefs.getString('role') == 'family') {
      await Scheduler.showNow(
        DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000,
        n.title ?? '',
        n.body ?? '',
        channel: Scheduler.familyChannel,
        payload: 'alert|${m.data['mapUrl'] ?? ''}|${m.data['seniorId'] ?? ''}',
      );
    }
  });

  FirebaseMessaging.onMessageOpenedApp.listen((m) => onPushOpened?.call(m.data));
  final initial = await fm.getInitialMessage();
  if (initial != null) {
    Future.delayed(const Duration(milliseconds: 800), () => onPushOpened?.call(initial.data));
  }
}
