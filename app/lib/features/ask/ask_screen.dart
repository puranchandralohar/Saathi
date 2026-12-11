import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/db.dart';
import '../../core/prefs.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../scam/scam_screen.dart';

/// Voice assistant for phone help. Hold the mic, speak, and hear a short step-by-step answer.
class AskScreen extends ConsumerStatefulWidget {
  final Uint8List? initialImage;
  const AskScreen({super.key, this.initialImage});
  @override
  ConsumerState<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends ConsumerState<AskScreen> {
  bool _listening = false;
  bool _busy = false;
  String _heard = '';
  String? _answer;
  Uint8List? _image;

  @override
  void initState() {
    super.initState();
    if (widget.initialImage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ask(tr('photo_question'), image: widget.initialImage));
    }
  }

  Future<void> _startListening() async {
    if (_busy) return;
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      if (mounted) tellUser(context, tr('mic_denied'));
      return;
    }
    setState(() {
      _listening = true;
      _heard = '';
    });
    final ok = await SpeechInput.start((text, _) {
      if (mounted) setState(() => _heard = text);
    });
    if (!ok && mounted) {
      setState(() => _listening = false);
      tellUser(context, tr('speech_unavailable'));
    }
  }

  Future<void> _stopListening() async {
    if (!_listening) return;
    await Future.delayed(const Duration(milliseconds: 600));
    await SpeechInput.stop();
    if (!mounted) return;
    setState(() => _listening = false);
    if (_heard.trim().isEmpty) {
      Voice.say(tr('didnt_hear'));
      return;
    }
    await _ask(_heard);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 1280, maxHeight: 1600, imageQuality: 70);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _ask(tr('photo_question'), image: bytes);
  }

  Future<void> _choosePhoto() async {
    Voice.say(tr('ask_photo'));
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BigTile(icon: Icons.photo_camera_rounded, label: tr('take_photo'), color: SaathiColors.teal, horizontal: true, onTap: () => Navigator.pop(ctx, ImageSource.camera)),
            const SizedBox(height: 12),
            BigTile(icon: Icons.photo_library_rounded, label: tr('choose_photo'), color: SaathiColors.warm, horizontal: true, onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
          ],
        ),
      ),
    );
    if (source != null) await _pickPhoto(source);
  }

  Future<void> _typeQuestion() async {
    final controller = TextEditingController();
    final q = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('type_question')),
        content: TextField(controller: controller, autofocus: true, maxLines: 4, maxLength: 1000, style: const TextStyle(fontSize: 22)),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(tr('ask'))),
        ],
      ),
    );
    if (q != null && q.trim().isNotEmpty) await _ask(q.trim());
  }

  String _mediaType(Uint8List b) {
    if (b.length > 4 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57) return 'image/webp';
    return 'image/jpeg';
  }

  Future<void> _ask(String question, {Uint8List? image}) async {
    setState(() {
      _busy = true;
      _heard = question;
      _answer = null;
      _image = image;
    });
    Voice.say(tr('thinking'));
    String answer;
    try {
      final res = await Api.call('POST', '/ask', body: {
        'question': question,
        'language': prefs.getString('lang') ?? 'en',
        if (image != null) 'image': {'data': base64Encode(image), 'mediaType': _mediaType(image)},
      });
      answer = res['answer'] as String;
      await AppDb.addHistory('ask', question);
    } on OfflineException {
      answer = tr('no_internet');
    } on ApiException catch (e) {
      answer = switch (e.code) {
        'daily_limit' => tr('daily_limit'),
        'too_large' || 'bad_image' => tr('something_wrong'),
        _ => tr('server_busy'),
      };
    } catch (_) {
      answer = tr('something_wrong');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _answer = answer;
    });
    Voice.say(answer);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SaathiPage(
      title: tr('ask_title'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_answer == null && !_busy && _heard.isEmpty) SpeakableText(tr('ask_hint')),
          if (_heard.isNotEmpty) ...[
            Text(tr('you_asked'), style: text.titleMedium),
            Text(_heard, style: text.bodyLarge),
            if (_image != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(_image!, height: 160, fit: BoxFit.contain)),
              ),
            const SizedBox(height: 12),
          ],
          if (_busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 6))),
          if (_answer != null)
            Card(
              color: SaathiColors.tealLight,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SpeakableText(_answer!, style: const TextStyle(fontSize: 24, height: 1.45, color: Colors.black87)),
                    const SpeakingWave(color: SaathiColors.teal),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Center(
            child: PulsingMic(
              active: _listening,
              onStart: _startListening,
              onStop: _stopListening,
              label: _listening ? tr('listening') : tr('hold_to_talk'),
            ),
          ),
          const SizedBox(height: 20),
          BigTile(icon: Icons.photo_camera_rounded, label: tr('ask_photo'), color: SaathiColors.warm, horizontal: true, onTap: _busy ? () {} : _choosePhoto),
          const SizedBox(height: 12),
          BigTile(
            icon: Icons.shield_rounded,
            label: tr('check_message'),
            color: SaathiColors.teal,
            horizontal: true,
            onTap: () => openPage(context, const ScamScreen()),
          ),
          const SizedBox(height: 12),
          TextButton.icon(onPressed: _busy ? null : _typeQuestion, icon: const Icon(Icons.keyboard_rounded, size: 30), label: Text(tr('type_instead'))),
        ],
      ),
    );
  }
}
