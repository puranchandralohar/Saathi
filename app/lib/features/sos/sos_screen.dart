import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/db.dart';
import '../../core/native.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../contacts/contacts.dart';

enum _Phase { countdown, calling, askAnswered, nextCountdown, answered, allTried }

/// SOS: 5-second countdown with Cancel, then SMS with location to every emergency contact,
/// alert family through the server, and call contacts one by one until someone answers.
class SosScreen extends ConsumerStatefulWidget {
  const SosScreen({super.key});
  @override
  ConsumerState<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends ConsumerState<SosScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _ring = AnimationController(vsync: this, duration: const Duration(seconds: 5));
  Timer? _tick;
  int _left = 5;
  _Phase _phase = _Phase.countdown;
  List<Contact> _contacts = [];
  int _current = 0;
  int _callStartedAt = 0;
  bool _awaitingReturn = false;
  String _status = '';
  Timer? _askTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCountdown(onDone: _trigger, speak: tr('sos_countdown_say'));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _askTimer?.cancel();
    _ring.dispose();
    super.dispose();
  }

  void _startCountdown({required VoidCallback onDone, String? speak}) {
    _tick?.cancel();
    _left = 5;
    if (speak != null) Voice.say(speak);
    _ring.value = 1;
    if (!reduceMotion(context)) _ring.reverse(from: 1);
    HapticFeedback.heavyImpact();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _left--);
      HapticFeedback.heavyImpact();
      if (_left <= 0) {
        t.cancel();
        onDone();
      }
    });
  }

  Future<void> _cancel() async {
    _tick?.cancel();
    _ring.stop();
    await Voice.say(tr('sos_cancelled'));
    if (mounted) Navigator.of(context).pop();
  }

  Future<Position?> _location() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      final last = await Geolocator.getLastKnownPosition();
      try {
        return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)),
        );
      } catch (_) {
        return last;
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _trigger() async {
    setState(() {
      _phase = _Phase.calling;
      _status = tr('sos_stay');
    });
    HapticFeedback.vibrate();
    final speaking = Voice.say(tr('sos_stay'));
    _contacts = await ContactsRepo.emergency();
    await AppDb.addHistory('sos', DateTime.now().toIso8601String());

    // Location, SMS and family alert run alongside the first call.
    unawaited(_notifyEveryone());

    await speaking;
    if (_contacts.isEmpty) {
      setState(() {
        _phase = _Phase.allTried;
        _status = tr('sos_no_contacts');
      });
      Voice.say(tr('sos_no_contacts'));
      return;
    }
    await _call(0);
  }

  Future<void> _notifyEveryone() async {
    final pos = await _location();
    final name = prefs.getString('name') ?? '';
    final link = pos == null ? null : 'https://maps.google.com/?q=${pos.latitude.toStringAsFixed(6)},${pos.longitude.toStringAsFixed(6)}';
    final text = link == null ? tr('sos_sms_noloc', {'name': name}) : tr('sos_sms', {'name': name, 'link': link});
    var sent = 0;
    if (await Permission.sms.isGranted) {
      for (final c in _contacts) {
        if (await Native.sendSms(c.phone, text)) sent++;
      }
    }
    await Api.enqueue('POST', '/sos', {if (pos != null) 'lat': pos.latitude, if (pos != null) 'lng': pos.longitude});
    if (mounted && sent > 0 && _phase == _Phase.calling) {
      setState(() => _status = '${tr('sos_stay')}\n${tr('sos_sms_sent', {'n': '$sent'})}');
    }
  }

  Future<void> _call(int i) async {
    _current = i;
    final c = _contacts[i];
    setState(() {
      _phase = _Phase.calling;
      _status = tr('sos_calling', {'name': c.name});
    });
    _callStartedAt = DateTime.now().millisecondsSinceEpoch;
    _awaitingReturn = true;
    await callNumber(c.phone);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_awaitingReturn || _phase != _Phase.calling) return;
    if (DateTime.now().millisecondsSinceEpoch - _callStartedAt < 4000) return; // still connecting
    _awaitingReturn = false;
    _afterCall();
  }

  /// Back from the phone call: did anyone pick up?
  Future<void> _afterCall() async {
    await Future.delayed(const Duration(milliseconds: 1500)); // call log is written after the call ends
    final c = _contacts[_current];
    final seconds = await Native.lastCallDuration(c.phone, _callStartedAt);
    if (!mounted) return;
    if (seconds > 0) {
      _answered();
    } else if (seconds == 0) {
      _goNext();
    } else {
      // We cannot read the call log: ask, and move on by ourselves after 20 seconds.
      setState(() => _phase = _Phase.askAnswered);
      Voice.say(tr('sos_did_answer', {'name': c.name}));
      _askTimer?.cancel();
      _askTimer = Timer(const Duration(seconds: 20), () {
        if (mounted && _phase == _Phase.askAnswered) _goNext();
      });
    }
  }

  void _answered() {
    _askTimer?.cancel();
    final name = _contacts[_current].name;
    setState(() {
      _phase = _Phase.answered;
      _status = tr('sos_answered', {'name': name});
    });
    Voice.say(_status);
  }

  /// "I am safe now": stop the SOS sequence.
  Future<void> _safe() async {
    _tick?.cancel();
    _askTimer?.cancel();
    _awaitingReturn = false;
    await Voice.say(tr('sos_stop'));
    if (mounted) Navigator.of(context).pop();
  }

  void _goNext() {
    _askTimer?.cancel();
    if (_current + 1 >= _contacts.length) {
      setState(() {
        _phase = _Phase.allTried;
        _status = tr('sos_all_tried');
      });
      Voice.say(_status);
      return;
    }
    final next = _contacts[_current + 1];
    setState(() => _phase = _Phase.nextCountdown);
    _startCountdown(onDone: () => _call(_current + 1), speak: tr('sos_call_next', {'name': next.name, 'n': '5'}));
  }

  Future<void> _call112() async {
    await launchUrl(Uri(scheme: 'tel', path: AppConfig.emergencyNumber));
  }

  Widget _countdownRing(String bigText) {
    return AnimatedBuilder(
      animation: _ring,
      builder: (context, _) => SizedBox(
        width: 260,
        height: 260,
        child: CustomPaint(
          painter: _RingPainter(progress: reduceMotion(context) ? _left / 5 : _ring.value),
          child: Center(
            child: Text(bigText, style: const TextStyle(fontSize: 110, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
        ),
      ),
    );
  }

  Widget _bigButton(String label, IconData icon, Color bg, Color fg, VoidCallback onTap, {double height = 110}) => SizedBox(
        height: height,
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onTap,
          style: FilledButton.styleFrom(backgroundColor: bg, foregroundColor: fg, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
          icon: Icon(icon, size: 44),
          label: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final inCountdown = _phase == _Phase.countdown || _phase == _Phase.nextCountdown;
    return PopScope(
      canPop: !inCountdown,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && inCountdown) {
          _phase == _Phase.countdown ? _cancel() : _safe();
        }
      },
      child: Scaffold(
        backgroundColor: SaathiColors.sos,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(tr('sos_title'), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Colors.white)),
                const SizedBox(height: 12),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (inCountdown) ...[
                            _countdownRing('$_left'),
                            const SizedBox(height: 16),
                            Text(
                              _phase == _Phase.countdown
                                  ? tr('sos_countdown', {'n': '$_left'})
                                  : tr('sos_call_next', {'name': _contacts[_current + 1].name, 'n': '$_left'}),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 28, color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                          ] else ...[
                            Icon(
                              _phase == _Phase.answered ? Icons.check_circle_rounded : Icons.support_agent_rounded,
                              size: 140,
                              color: Colors.white,
                            ),
                            const SizedBox(height: 16),
                            Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
                            const SizedBox(height: 8),
                            const SpeakingWave(color: Colors.white),
                          ],
                          if (_phase == _Phase.askAnswered) ...[
                            const SizedBox(height: 16),
                            Text(tr('sos_did_answer', {'name': _contacts[_current].name}),
                                textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, color: Colors.white, fontWeight: FontWeight.w800)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                // At most two big actions at a time.
                if (_phase == _Phase.countdown)
                  _bigButton(tr('sos_cancel'), Icons.close_rounded, Colors.white, SaathiColors.sos, _cancel, height: 130),
                if (_phase == _Phase.nextCountdown)
                  _bigButton(tr('sos_stop'), Icons.check_rounded, Colors.white, SaathiColors.sos, _safe, height: 120),
                if (_phase == _Phase.askAnswered) ...[
                  _bigButton(tr('yes'), Icons.check_rounded, Colors.white, SaathiColors.good, _answered),
                  const SizedBox(height: 16),
                  _bigButton(tr('call_next_now'), Icons.call_rounded, Colors.white, SaathiColors.sos, _goNext),
                ],
                if (_phase == _Phase.calling && _contacts.isNotEmpty)
                  _bigButton(tr('sos_stop'), Icons.check_rounded, Colors.white, SaathiColors.sos, _safe),
                if (_phase == _Phase.allTried || _phase == _Phase.answered) ...[
                  _bigButton(tr('call_112'), Icons.local_police_rounded, Colors.white, SaathiColors.sos, _call112),
                  const SizedBox(height: 16),
                  _bigButton(tr('home'), Icons.home_rounded, Colors.white24, Colors.white, () => Navigator.of(context).pop(), height: 80),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  _RingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 12;
    final bg = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18;
    final fg = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 18;
    canvas.drawCircle(center, radius, bg);
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -math.pi / 2, 2 * math.pi * progress.clamp(0, 1), false, fg);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}
