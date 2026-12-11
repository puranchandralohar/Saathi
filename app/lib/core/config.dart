/// Build-time configuration. Pass values with --dart-define when building:
///   flutter build apk --release --dart-define=API_BASE_URL=https://your-app.onrender.com --dart-define=APP_TOKEN=...
/// No AI API key is ever in the app: only the backend has it.
class AppConfig {
  static const apiBase = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:3000');
  static const appToken = String.fromEnvironment('APP_TOKEN', defaultValue: 'dev-token');
  static const appVersion = '1.0.0';

  /// Emergency number in India (police, fire, ambulance).
  static const emergencyNumber = '112';

  /// National cyber-crime helpline.
  static const cyberHelpline = '1930';
}
