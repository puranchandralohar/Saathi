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
import 'scam_rules.dart';

class ScamResult {
  final String verdict; // scam | suspicious | safe | not_sure
  final String reason;
  final String advice;
  final bool offline;
  ScamResult(this.verdict, this.reason, this.advice, {this.offline = false});
}

/// Builds a result in the user's language from rule signals.
ScamResult resultFromRules(String verdict, List<String> signals, {bool offline = false}) {
  const order = ['digital_arrest', 'apk_link', 'otp_request', 'upi_receive_pin', 'remote_app', 'lookalike_domain', 'kyc_block', 'lottery_prize', 'parcel_seized', 'electricity_cut', 'job_investment', 'account_block', 'refund_payment', 'short_link', 'ip_link', 'cheap_domain', 'link_with_threat', 'injection', 'urgent_pressure'];
  final top = order.firstWhere(signals.contains, orElse: () => '');
  final v = verdict == 'none' ? 'not_sure' : verdict;
  final reason = top.isNotEmpty ? tr('sig_$top') : (v == 'not_sure' ? tr('reason_not_sure') : tr('reason_many'));
  final advice = switch (v) { 'scam' => tr('advice_scam'), 'suspicious' => tr('advice_suspicious'), _ => tr('advice_not_sure') };
  return ScamResult(v, reason, advice, offline: offline);
}

Future<ScamResult> checkMessage(String text) async {
  final rules = runScamRules(text);
  if (rules.confident) return resultFromRules('scam', rules.signals);
  try {
    final res = await Api.call('POST', '/scam-check', body: {'text': text, 'language': prefs.getString('lang') ?? 'en'}, timeout: const Duration(seconds: 60));
    final verdict = res['verdict'] as String;
    if (res['source'] == 'rules') return resultFromRules(verdict, (res['signals'] as List? ?? []).cast<String>());
    return ScamResult(verdict, res['reason'] as String, res['advice'] as String);
  } on OfflineException {
    return resultFromRules(rules.verdict, rules.signals, offline: true);
  } catch (_) {
    return resultFromRules(rules.verdict, rules.signals, offline: true);
  }
}

/// Paste or share a message → Scam / Suspicious / Safe / Not sure, spoken aloud.
class ScamScreen extends ConsumerStatefulWidget {
  final String? initialText;
  const ScamScreen({super.key, this.initialText});
  @override
  ConsumerState<ScamScreen> createState() => _ScamScreenState();
}

class _ScamScreenState extends ConsumerState<ScamScreen> {
  late final _text = TextEditingController(text: widget.initialText ?? '');
  ScamResult? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if ((widget.initialText ?? '').trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text?.trim() ?? '';
    if (t.isEmpty) {
      if (mounted) tellUser(context, tr('clipboard_empty'));
      return;
    }
    _text.text = t;
    await _check();
  }

  Future<void> _check() async {
    final t = _text.text.trim();
    if (t.isEmpty) {
      tellUser(context, tr('paste_hint'));
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    Voice.say(tr('thinking'));
    final r = await checkMessage(t.length > 4000 ? t.substring(0, 4000) : t);
    await AppDb.addHistory('scam', r.verdict);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r;
    });
    Voice.say('${tr('verdict_${r.verdict}')}. ${r.reason} ${r.advice}');
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return SaathiPage(
      title: tr('scam_title'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (r == null && !_busy) ...[
            SpeakableText(tr('paste_hint')),
            const SizedBox(height: 12),
          ],
          if (r != null) _ResultCard(r),
          if (_busy) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(strokeWidth: 6))),
          const SizedBox(height: 12),
          BigTile(icon: Icons.content_paste_rounded, label: tr('paste'), color: Theme.of(context).colorScheme.primary, onTap: _busy ? () {} : _paste, horizontal: true),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            minLines: 3,
            maxLines: 8,
            maxLength: 4000,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(hintText: tr('paste')),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: _busy ? null : _check, icon: const Icon(Icons.shield_rounded, size: 32), label: Text(tr('check_now'))),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final ScamResult r;
  const _ResultCard(this.r);

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (r.verdict) {
      'scam' => (SaathiColors.sos, Icons.dangerous_rounded),
      'suspicious' => (SaathiColors.caution, Icons.warning_rounded),
      'safe' => (SaathiColors.good, Icons.verified_user_rounded),
      _ => (Colors.blueGrey.shade700, Icons.help_rounded),
    };
    return Card(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: Colors.white, size: 56),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('verdict_${r.verdict}'), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Colors.white))),
              LabeledIconButton(
                icon: Icons.volume_up_rounded,
                label: tr('listen'),
                color: Colors.white,
                onTap: () => Voice.say('${tr('verdict_${r.verdict}')}. ${r.reason} ${r.advice}'),
              ),
            ]),
            const SizedBox(height: 12),
            Text(r.reason, style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 10),
            Text(r.advice, style: const TextStyle(fontSize: 22, color: Colors.white, height: 1.35)),
            if (r.offline) ...[
              const SizedBox(height: 10),
              Text(tr('offline_check_note'), style: const TextStyle(fontSize: 18, color: Colors.white70)),
            ],
          ],
        ),
      ),
    );
  }
}
