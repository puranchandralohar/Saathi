import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/api.dart';
import 'core/prefs.dart';
import 'core/speech.dart';
import 'core/strings.dart';
import 'core/theme.dart';
import 'features/ask/ask_screen.dart';
import 'features/background.dart';
import 'features/checkin/checkin_screen.dart';
import 'features/family/family_home_screen.dart';
import 'features/home/home_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/push.dart';
import 'features/reminders/alarm_ring_screen.dart';
import 'features/reminders/reminder_repo.dart';
import 'features/reminders/reminders_screen.dart';
import 'features/reminders/scheduler.dart';
import 'features/scam/scam_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// Notification taps can arrive before the app is built; keep them until it is.
NotificationResponse? pendingNotification;
void Function(NotificationResponse r)? _notificationHandler;

void onNotificationResponse(NotificationResponse r) {
  final h = _notificationHandler;
  if (h != null) {
    h(r);
  } else {
    pendingNotification = r;
  }
}

class SaathiApp extends ConsumerStatefulWidget {
  const SaathiApp({super.key});
  @override
  ConsumerState<SaathiApp> createState() => _SaathiAppState();
}

class _SaathiAppState extends ConsumerState<SaathiApp> with WidgetsBindingObserver {
  Timer? _dueTimer;
  bool _ringOpen = false;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;

  NavigatorState? get _nav => navigatorKey.currentState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notificationHandler = _handleNotification;
    onPushOpened = _handlePush;
    onRemindersSynced = () => ref.read(remindersVersion.notifier).bump();

    _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(_handleShared, onError: (_) {});
    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      if (files.isNotEmpty) {
        Future.delayed(const Duration(milliseconds: 600), () => _handleShared(files));
        ReceiveSharingIntent.instance.reset();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final launch = await notifications.getNotificationAppLaunchDetails();
      final pending = pendingNotification ?? (launch?.didNotificationLaunchApp == true ? launch!.notificationResponse : null);
      pendingNotification = null;
      if (pending != null) {
        _handleNotification(pending);
      } else {
        _checkDue();
      }
      _onResume();
    });
    // While the app is open, show the alarm screen as soon as something is due.
    _dueTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkDue());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dueTimer?.cancel();
    _shareSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkDue();
      _onResume();
    } else if (state == AppLifecycleState.paused) {
      Voice.stop();
    }
  }

  Future<void> _onResume() async {
    final s = ref.read(settingsProvider);
    if (!s.onboarded) return;
    await Api.flushOutbox();
    if (s.isSenior) {
      final changed = await ReminderRepo.sync();
      if (changed) ref.read(remindersVersion.notifier).bump();
      await Scheduler.rescheduleAll();
      await sendStatus();
      await refreshFamilyLinkFlag();
    }
  }

  /// If a reminder is ringing (within its 30 minutes) and not answered, show the alarm screen.
  Future<void> _checkDue() async {
    final s = ref.read(settingsProvider);
    if (_ringOpen || !s.onboarded || !s.isSenior) return;
    final now = DateTime.now();
    for (final r in await ReminderRepo.all()) {
      for (final t in r.occurrencesBetween(now.subtract(const Duration(minutes: 30)), now)) {
        final dose = await ReminderRepo.doseRow(r.id, t);
        final status = dose?['status'] as String?;
        if (status == 'taken' || status == 'missed') continue;
        if (status == 'snoozed') {
          final actedAt = DateTime.fromMillisecondsSinceEpoch(dose!['acted_at'] as int);
          if (now.difference(actedAt) < const Duration(minutes: 9, seconds: 30)) continue;
        }
        await _openRing(r.id, t);
        return;
      }
    }
  }

  Future<void> _openRing(String reminderId, DateTime at) async {
    if (_ringOpen) return;
    final r = await ReminderRepo.byId(reminderId);
    if (r == null || _nav == null) return;
    _ringOpen = true;
    await _nav!.push(MaterialPageRoute(builder: (_) => AlarmRingScreen(reminder: r, at: at)));
    _ringOpen = false;
  }

  Future<void> _handleNotification(NotificationResponse resp) async {
    final payload = resp.payload ?? '';
    final parts = payload.split('|');
    switch (parts.first) {
      case 'dose':
        if (parts.length < 3) return;
        final r = await ReminderRepo.byId(parts[1]);
        if (r == null) return;
        final at = DateTime.fromMillisecondsSinceEpoch(int.parse(parts[2]));
        if (resp.actionId == 'taken') {
          await ReminderRepo.setDose(r.id, at, 'taken', title: r.title);
          await Scheduler.cancelOccurrence(r, at);
          ref.read(remindersVersion.notifier).bump();
          Voice.say(tr('marked_taken'));
        } else if (resp.actionId == 'later') {
          await ReminderRepo.setDose(r.id, at, 'snoozed', title: r.title);
          ref.read(remindersVersion.notifier).bump();
          Voice.say(tr('will_remind_10'));
        } else {
          await _openRing(r.id, at);
        }
      case 'checkin':
        _nav?.push(MaterialPageRoute(builder: (_) => const CheckinScreen()));
      case 'reminders':
        _nav?.push(MaterialPageRoute(builder: (_) => const RemindersScreen()));
      case 'test':
        Voice.say(tr('step_ok'));
      case 'alert':
        if (parts.length > 1 && parts[1].isNotEmpty) {
          launchUrl(Uri.parse(parts[1]), mode: LaunchMode.externalApplication);
        }
        ref.read(familyVersion.notifier).bump();
    }
  }

  void _handlePush(Map<String, dynamic> data) {
    final map = (data['mapUrl'] ?? '') as String;
    if (map.isNotEmpty) launchUrl(Uri.parse(map), mode: LaunchMode.externalApplication);
    ref.read(familyVersion.notifier).bump();
  }

  /// Text/links shared from WhatsApp or SMS go to the scam checker; images go to the assistant.
  Future<void> _handleShared(List<SharedMediaFile> files) async {
    if (files.isEmpty || _nav == null || !ref.read(settingsProvider).onboarded) return;
    final f = files.first;
    if (f.type == SharedMediaType.text || f.type == SharedMediaType.url) {
      final text = [f.path, f.message ?? ''].where((s) => s.isNotEmpty).join('\n');
      _nav!.push(MaterialPageRoute(builder: (_) => ScamScreen(initialText: text)));
    } else if (f.type == SharedMediaType.image) {
      try {
        final bytes = await File(f.path).readAsBytes();
        if (bytes.length > 4 * 1024 * 1024) return;
        _nav!.push(MaterialPageRoute(builder: (_) => AskScreen(initialImage: bytes)));
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final Widget home = !s.onboarded
        ? const OnboardingScreen()
        : s.isSenior
            ? const HomeScreen()
            : const FamilyHomeScreen();
    return MaterialApp(
      key: ValueKey('${s.lang}-${s.role}-${s.onboarded}'),
      navigatorKey: navigatorKey,
      title: 'Saathi',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (s.themeMode) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // The chosen size, but never smaller than the phone's own setting.
        final phoneScale = mq.textScaler.scale(1);
        final scale = phoneScale > s.textScale ? phoneScale : s.textScale;
        return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(scale.clamp(1.0, 1.8))), child: child!);
      },
      home: home,
    );
  }
}
