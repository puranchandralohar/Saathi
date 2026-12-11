import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'db.dart';
import 'prefs.dart';

class OfflineException implements Exception {}

class ApiException implements Exception {
  final int status;
  final String code;
  ApiException(this.status, this.code);
  @override
  String toString() => 'ApiException($status, $code)';
}

/// Talks to the Saathi backend. The backend holds the AI key; the app only holds a device token.
class Api {
  static String? get _deviceId => prefs.getString('deviceId');
  static String? get _deviceSecret => prefs.getString('deviceSecret');
  static bool get isRegistered => _deviceId != null && _deviceSecret != null;

  /// Free Render servers sleep and take up to ~50 s to wake, so be patient.
  static const _timeout = Duration(seconds: 60);

  static Map<String, String> _headers({bool auth = true}) => {
        'Content-Type': 'application/json',
        'X-App-Token': AppConfig.appToken,
        if (auth && isRegistered) 'Authorization': 'Bearer $_deviceId.$_deviceSecret',
      };

  static Future<Map<String, dynamic>> _send(String method, String path, {Object? body, bool auth = true, Duration? timeout}) async {
    final uri = Uri.parse('${AppConfig.apiBase}/v1$path');
    final req = http.Request(method, uri)..headers.addAll(_headers(auth: auth));
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      final streamed = await http.Client().send(req).timeout(timeout ?? _timeout);
      res = await http.Response.fromStream(streamed);
    } on SocketException {
      throw OfflineException();
    } on TimeoutException {
      throw OfflineException();
    } on http.ClientException {
      throw OfflineException();
    }
    Map<String, dynamic> json;
    try {
      json = res.body.isEmpty ? {} : jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      json = {};
    }
    if (res.statusCode >= 400) {
      if (res.statusCode == 401 && json['error'] == 'bad_device_token') {
        // Server data was deleted or reset: register again next time.
        await prefs.remove('deviceId');
        await prefs.remove('deviceSecret');
      }
      throw ApiException(res.statusCode, (json['error'] ?? 'error').toString());
    }
    return json;
  }

  /// Registers this phone once. Safe to call often.
  static Future<bool> ensureRegistered() async {
    if (isRegistered) return true;
    final role = prefs.getString('role');
    if (role == null) return false;
    try {
      final res = await _send('POST', '/devices/register', auth: false, body: {
        'role': role,
        'name': prefs.getString('name') ?? '',
        'language': prefs.getString('lang') ?? 'en',
        'timezone': 'Asia/Kolkata',
      });
      await prefs.setString('deviceId', res['deviceId'] as String);
      await prefs.setString('deviceSecret', res['deviceSecret'] as String);
      final fcm = prefs.getString('fcmToken');
      await _send('PATCH', '/devices/me', body: {'fcmToken': ?fcm});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Authenticated call. Throws OfflineException or ApiException.
  static Future<Map<String, dynamic>> call(String method, String path, {Object? body, Duration? timeout}) async {
    if (!await ensureRegistered()) throw OfflineException();
    return _send(method, path, body: body, timeout: timeout);
  }

  /// For status updates that must reach the server eventually (doses, check-ins, SOS).
  /// Saved locally first, then sent; retried later if offline.
  static Future<void> enqueue(String method, String path, Map<String, dynamic> body) async {
    final db = await AppDb.get();
    await db.insert('outbox', {
      'method': method,
      'path': path,
      'body': jsonEncode(body),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    unawaited(flushOutbox());
  }

  static bool _flushing = false;

  static Future<void> flushOutbox() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final db = await AppDb.get();
      final rows = await db.query('outbox', orderBy: 'id', limit: 50);
      for (final r in rows) {
        try {
          await call(r['method'] as String, r['path'] as String, body: jsonDecode(r['body'] as String));
          await db.delete('outbox', where: 'id = ?', whereArgs: [r['id']]);
        } on OfflineException {
          break; // try again later
        } on ApiException catch (e) {
          // Bad requests will never succeed; drop them. Server errors: keep for later.
          if (e.status < 500 && e.status != 429) {
            await db.delete('outbox', where: 'id = ?', whereArgs: [r['id']]);
          } else {
            break;
          }
        }
      }
      // Drop anything older than 7 days.
      final weekAgo = DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      await db.delete('outbox', where: 'created_at < ?', whereArgs: [weekAgo]);
    } finally {
      _flushing = false;
    }
  }

  static Future<void> updateFcmToken(String token) async {
    await prefs.setString('fcmToken', token);
    if (!isRegistered) return;
    try {
      await call('PATCH', '/devices/me', body: {'fcmToken': token});
    } catch (_) {}
  }

  static Future<void> updateProfile() async {
    if (!isRegistered) return;
    try {
      await call('PATCH', '/devices/me', body: {
        'name': prefs.getString('name') ?? '',
        'language': prefs.getString('lang') ?? 'en',
      });
    } catch (_) {}
  }

  static Future<void> deleteServerData() async {
    if (!isRegistered) return;
    await call('DELETE', '/devices/me');
  }
}
