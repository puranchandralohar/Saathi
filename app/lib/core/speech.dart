import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'strings.dart';

/// Text-to-speech for the whole app. [speaking] drives the "speaking" waveform animation.
class Voice {
  static final FlutterTts _tts = FlutterTts();
  static final ValueNotifier<bool> speaking = ValueNotifier(false);
  static bool _ready = false;
  static String? _lang;

  static Future<void> _init() async {
    if (!_ready) {
      _ready = true;
      _tts.setStartHandler(() => speaking.value = true);
      _tts.setCompletionHandler(() => speaking.value = false);
      _tts.setCancelHandler(() => speaking.value = false);
      _tts.setErrorHandler((_) => speaking.value = false);
      await _tts.setSpeechRate(0.42); // slow and clear
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
    }
    if (_lang != Tr.lang) {
      _lang = Tr.lang;
      final locale = languageInfo[Tr.lang]?.$3 ?? 'en-IN';
      final ok = await _tts.isLanguageAvailable(locale);
      await _tts.setLanguage(ok == true ? locale : 'en-IN');
    }
  }

  /// Speaks [text], interrupting anything already being said.
  static Future<void> say(String text) async {
    if (text.trim().isEmpty) return;
    try {
      await _init();
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {
      speaking.value = false;
    }
  }

  static Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
    speaking.value = false;
  }
}

/// Speech-to-text, used by hold-to-talk buttons.
class SpeechInput {
  static final SpeechToText _stt = SpeechToText();
  static bool? _available;

  static Future<bool> init() async {
    if (_available == true) return true;
    try {
      _available = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      _available = false;
    }
    return _available!;
  }

  static bool get isListening => _stt.isListening;

  /// Starts listening in the user's language. [onText] gets partial and final text.
  static Future<bool> start(void Function(String text, bool isFinal) onText) async {
    if (!await init()) return false;
    final locale = (languageInfo[Tr.lang]?.$3 ?? 'en-IN').replaceAll('-', '_');
    await Voice.stop();
    await _stt.listen(
      onResult: (SpeechRecognitionResult r) => onText(r.recognizedWords, r.finalResult),
      listenOptions: SpeechListenOptions(
        localeId: locale,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 6),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
      ),
    );
    return true;
  }

  static Future<void> stop() => _stt.stop();
  static Future<void> cancel() => _stt.cancel();
}
