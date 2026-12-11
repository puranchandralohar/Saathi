import 'package:flutter/services.dart';

/// Small Android-only features implemented in MainActivity.kt.
class Native {
  static const _ch = MethodChannel('saathi/native');

  /// Sends an SMS directly (needs SEND_SMS). Returns false if not allowed or failed.
  static Future<bool> sendSms(String to, String text) async {
    try {
      return await _ch.invokeMethod<bool>('sendSms', {'to': to, 'text': text}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Duration in seconds of the most recent outgoing call to [number] made after [sinceMs].
  /// Returns -1 when unknown (no READ_CALL_LOG permission or no record).
  static Future<int> lastCallDuration(String number, int sinceMs) async {
    try {
      return await _ch.invokeMethod<int>('lastCallDuration', {'number': number, 'since': sinceMs}) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  static Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      return await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _ch.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  /// Opens the manufacturer's auto-start screen (Xiaomi, Oppo, Vivo, Realme...). Returns false if none found.
  static Future<bool> openAutoStartSettings() async {
    try {
      return await _ch.invokeMethod<bool>('openAutoStart') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String> manufacturer() async {
    try {
      return (await _ch.invokeMethod<String>('manufacturer') ?? '').toLowerCase();
    } catch (_) {
      return '';
    }
  }

  static Future<void> openAppSettings() async {
    try {
      await _ch.invokeMethod('openAppSettings');
    } catch (_) {}
  }

  /// Android 14+ may block alarms from showing over the lock screen unless allowed.
  static Future<bool> canUseFullScreenIntent() async {
    try {
      return await _ch.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }
}
