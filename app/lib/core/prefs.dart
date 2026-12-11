import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'strings.dart';

/// Loaded once in main() (and in background isolates) before anything else.
late SharedPreferences prefs;

Future<void> initPrefs() async {
  prefs = await SharedPreferences.getInstance();
  Tr.lang = prefs.getString('lang') ?? 'en';
}

class Settings {
  final String lang;
  final String name;
  final String? role; // 'senior' | 'family'
  final bool onboarded;
  final int textSize; // 0 normal, 1 large, 2 extra large
  final String themeMode; // system | light | dark
  final bool speakTitles;
  final int checkinHour;

  const Settings({
    required this.lang,
    required this.name,
    required this.role,
    required this.onboarded,
    required this.textSize,
    required this.themeMode,
    required this.speakTitles,
    required this.checkinHour,
  });

  bool get isSenior => role != 'family';
  double get textScale => const [1.0, 1.2, 1.4][textSize.clamp(0, 2)];

  static Settings load() => Settings(
        lang: prefs.getString('lang') ?? 'en',
        name: prefs.getString('name') ?? '',
        role: prefs.getString('role'),
        onboarded: prefs.getBool('onboarded') ?? false,
        textSize: prefs.getInt('textSize') ?? 1,
        themeMode: prefs.getString('themeMode') ?? 'system',
        speakTitles: prefs.getBool('speakTitles') ?? true,
        checkinHour: prefs.getInt('checkinHour') ?? 9,
      );
}

class SettingsNotifier extends Notifier<Settings> {
  @override
  Settings build() => Settings.load();

  Future<void> _set(Future<bool> Function() write) async {
    await write();
    Tr.lang = prefs.getString('lang') ?? 'en';
    state = Settings.load();
  }

  Future<void> setLang(String v) => _set(() => prefs.setString('lang', v));
  Future<void> setName(String v) => _set(() => prefs.setString('name', v.trim()));
  Future<void> setRole(String v) => _set(() => prefs.setString('role', v));
  Future<void> setOnboarded(bool v) => _set(() => prefs.setBool('onboarded', v));
  Future<void> setTextSize(int v) => _set(() => prefs.setInt('textSize', v));
  Future<void> setThemeMode(String v) => _set(() => prefs.setString('themeMode', v));
  Future<void> setSpeakTitles(bool v) => _set(() => prefs.setBool('speakTitles', v));
  Future<void> setCheckinHour(int v) => _set(() => prefs.setInt('checkinHour', v));

  Future<void> resetAll() async {
    await prefs.clear();
    Tr.lang = 'en';
    state = Settings.load();
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);
