import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'prefs.dart';
import 'speech.dart';
import 'strings.dart';

bool reduceMotion(BuildContext context) => MediaQuery.of(context).disableAnimations;

/// Shows a message on screen and reads it aloud.
void tellUser(BuildContext context, String text, {bool speak = true}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  if (speak) Voice.say(text);
}

/// Opens a page with a soft fade transition.
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

/// Every screen uses this: visible Back and Home buttons, a Listen button,
/// and the title is spoken when the screen opens (if enabled in settings).
class SaathiPage extends ConsumerStatefulWidget {
  final String title;
  final Widget body;
  final bool showHome;
  final bool showBack;
  final String? speakOnOpen;
  final List<Widget> actions;
  final Color? background;

  const SaathiPage({
    super.key,
    required this.title,
    required this.body,
    this.showHome = true,
    this.showBack = true,
    this.speakOnOpen,
    this.actions = const [],
    this.background,
  });

  @override
  ConsumerState<SaathiPage> createState() => _SaathiPageState();
}

class _SaathiPageState extends ConsumerState<SaathiPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = ref.read(settingsProvider);
      if (widget.speakOnOpen != null) {
        Voice.say(widget.speakOnOpen!);
      } else if (s.speakTitles) {
        Voice.say(widget.title);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: widget.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 12,
        title: Row(
          children: [
            if (widget.showBack && canPop) ...[
              LabeledIconButton(
                icon: Icons.arrow_back_rounded,
                label: tr('back'),
                onTap: () {
                  Voice.stop();
                  Navigator.of(context).maybePop();
                },
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          ...widget.actions,
          LabeledIconButton(icon: Icons.volume_up_rounded, label: tr('listen'), onTap: () => Voice.say(widget.speakOnOpen ?? widget.title)),
          if (widget.showHome && canPop)
            LabeledIconButton(
              icon: Icons.home_rounded,
              label: tr('home'),
              onTap: () {
                Voice.stop();
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(child: widget.body),
    );
  }
}

/// Icon with a text label underneath. Never an unlabeled icon.
class LabeledIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  const LabeledIconButton({super.key, required this.icon, required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 30, color: c),
                Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c), maxLines: 1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A giant rounded button: big icon, big label. Used on home and main screens.
class BigTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color? foreground;
  final VoidCallback onTap;
  final String? subtitle;
  final bool horizontal;

  const BigTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.foreground,
    this.subtitle,
    this.horizontal = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = foreground ?? Colors.white;
    final content = horizontal
        ? Row(
            children: [
              Icon(icon, size: 44, color: fg),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: fg)),
                    if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 18, color: fg.withValues(alpha: 0.9))),
                  ],
                ),
              ),
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 56, color: fg),
              const SizedBox(height: 10),
              Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: fg, height: 1.15)),
              if (subtitle != null) Text(subtitle!, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: fg)),
            ],
          );
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: color,
        elevation: 3,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88),
            child: Padding(padding: const EdgeInsets.all(18), child: content),
          ),
        ),
      ),
    );
  }
}

/// Text with a speaker button next to it: tap to hear it.
class SpeakableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const SpeakableText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(text, style: style ?? Theme.of(context).textTheme.bodyLarge)),
        LabeledIconButton(icon: Icons.volume_up_rounded, label: tr('listen'), onTap: () => Voice.say(text)),
      ],
    );
  }
}

/// Gentle bars that move while Saathi is speaking.
class SpeakingWave extends StatefulWidget {
  final Color? color;
  const SpeakingWave({super.key, this.color});

  @override
  State<SpeakingWave> createState() => _SpeakingWaveState();
}

class _SpeakingWaveState extends State<SpeakingWave> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ValueListenableBuilder<bool>(
      valueListenable: Voice.speaking,
      builder: (context, speaking, _) {
        if (!speaking) {
          if (_c.isAnimating) _c.stop();
          return const SizedBox(height: 36);
        }
        if (reduceMotion(context)) {
          return SizedBox(height: 36, child: Icon(Icons.graphic_eq_rounded, color: color, size: 36));
        }
        if (!_c.isAnimating) _c.repeat();
        return SizedBox(
          height: 36,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(7, (i) {
                final v = (math.sin((_c.value * 2 * math.pi) + i * 0.9) + 1) / 2;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 7,
                  height: 8 + 26 * v,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}

/// Big round microphone with a pulsing ring while [active].
class PulsingMic extends StatefulWidget {
  final bool active;
  final double size;
  final String label;
  final VoidCallback onStart;
  final VoidCallback onStop;

  const PulsingMic({super.key, required this.active, required this.onStart, required this.onStop, required this.label, this.size = 170});

  @override
  State<PulsingMic> createState() => _PulsingMicState();
}

class _PulsingMicState extends State<PulsingMic> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didUpdateWidget(covariant PulsingMic old) {
    super.didUpdateWidget(old);
    if (widget.active && !reduceMotion(context)) {
      _c.repeat();
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.active ? Colors.red.shade600 : scheme.primary;
    return Semantics(
      button: true,
      label: widget.label,
      // Raw pointer events: start on finger down, stop on finger up, however long it is held.
      child: Listener(
        onPointerDown: (_) => widget.onStart(),
        onPointerUp: (_) => widget.onStop(),
        onPointerCancel: (_) => widget.onStop(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: widget.size * 1.5,
              height: widget.size * 1.5,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, child) => Stack(
                  alignment: Alignment.center,
                  children: [
                    if (widget.active)
                      Container(
                        width: widget.size * (1 + 0.45 * _c.value),
                        height: widget.size * (1 + 0.45 * _c.value),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.35 * (1 - _c.value))),
                      ),
                    child!,
                  ],
                ),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 6))],
                  ),
                  child: Icon(widget.active ? Icons.mic_rounded : Icons.mic_none_rounded, size: widget.size * 0.5, color: Colors.white),
                ),
              ),
            ),
            Text(widget.label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}

/// Large yes/no dialog with spoken question.
Future<bool> confirmDialog(BuildContext context, String question, {String? yes, String? no}) async {
  Voice.say(question);
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(question, style: Theme.of(ctx).textTheme.titleLarge),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no ?? tr('no'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes ?? tr('yes'))),
      ],
    ),
  );
  return res ?? false;
}

String greetingFor(DateTime t) {
  if (t.hour < 12) return tr('good_morning');
  if (t.hour < 17) return tr('good_afternoon');
  return tr('good_evening');
}

String timeAgo(int? ms) {
  if (ms == null) return '-';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 2) return tr('just_now');
  if (d.inMinutes < 60) return tr('minutes_ago', {'n': '${d.inMinutes}'});
  if (d.inHours < 48) return tr('hours_ago', {'n': '${d.inHours}'});
  return tr('days_ago', {'n': '${d.inDays}'});
}
