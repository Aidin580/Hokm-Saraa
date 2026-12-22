import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_store.dart';
import 'models.dart';

/// Mirrors web APP_VERSION (src/lib/client.ts). Bump together with store releases.
const appVersion = '1.0.0';

class ApiException implements Exception {
  final int status;
  final String code;
  const ApiException(this.status, this.code);

  bool get isNetwork => status == 0;

  @override
  String toString() => 'ApiException($status, $code)';
}

class MeResult {
  final Me me;
  final int unread;
  const MeResult(this.me, this.unread);
}

/// HTTP client for the same backend the web app uses.
/// Base URL is baked in at build time:
///   flutter build apk --dart-define=API_URL=https://hokm-saraa.vercel.app
class ApiClient {
  final String baseUrl;
  final SharedPreferences prefs;
  final List<http.Client> _clients;

  ApiClient({required this.prefs, String? baseUrl, http.Client? httpClient})
      : baseUrl = _trimSlash(
            baseUrl ?? const String.fromEnvironment('API_URL',
                defaultValue: 'https://hokm-saraa.vercel.app')),
        _clients =
            httpClient != null ? [httpClient] : _createClients();

  /// Two independent network stacks, tried in order per request:
  ///
  /// 1. Cronet — Chrome's own engine (TLS fingerprint, HTTP/2, QUIC,
  ///    happy-eyeballs). Browsers reach `*.vercel.app` fine from
  ///    Iranian networks while dart:io gets reset/timeout, because
  ///    DPI heuristics key on ClientHello fingerprints; Cronet
  ///    sends Chrome's.
  /// 2. Plain dart:io as a fallback if Cronet is unavailable.
  ///
  /// The earlier DoH-direct-IP client (1.1.1.1/8.8.8.8 pinned
  /// sockets) is gone: those resolver IPs are themselves filtered
  /// on many Iranian carriers, so every request died at connect
  /// time with ApiException(0, network) even on a healthy host.
  static List<http.Client> _createClients() {
    final clients = <http.Client>[];
    try {
      final engine = CronetEngine.build(
        cacheMode: CacheMode.memory,
        cacheMaxSize: 1024 * 1024,
        enableQuic: true,
        enableHttp2: true,
      );
      clients.add(CronetClient.fromCronetEngine(engine, closeEngine: false));
    } catch (e) {
      ErrorStore.report('cronet init failed, io only: $e');
    }
    clients.add(IOClient(HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)));
    return clients;
  }

  /// Runs [op] against each stack until one returns a response
  /// (any HTTP status counts as success — server errors are handled
  /// by [_decode]). Network failures fall through to the next stack;
  /// if all fail, throws ApiException(0, ...) carrying the last
  /// underlying error so the boot screen shows the real cause.
  Future<http.Response> _send(
      Future<http.Response> Function(http.Client client) op,
      String label,
      Duration timeout) async {
    final perTry = timeout > const Duration(seconds: 25)
        ? const Duration(seconds: 25)
        : timeout;
    Object? lastError;
    for (final client in _clients) {
      try {
        return await op(client).timeout(perTry);
      } catch (e) {
        lastError = e;
        ErrorStore.report('$label via ${client.runtimeType} failed: $e');
      }
    }
    throw ApiException(0, 'network: $lastError');
  }

  static String _trimSlash(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static const _tokenKey = 'hs_token';
  static const _meKey = 'hs_me';

  String? get token => prefs.getString(_tokenKey);

  Future<void> setToken(String? value) async {
    if (value == null || value.isEmpty) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, value);
    }
  }

  Map<String, String> _headers() {
    final t = token;
    return {
      'content-type': 'application/json',
      'x-app-version': appVersion,
      if (t != null && t.isNotEmpty) 'authorization': 'Bearer $t',
    };
  }

  Future<Map<String, dynamic>> _decode(http.Response res) async {
    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {
      data = {};
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(
          res.statusCode, (data['error'] ?? 'server_error').toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> getJson(String path,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final res = await _send(
        (client) =>
            client.get(Uri.parse('$baseUrl$path'), headers: _headers()),
        'GET $path',
        timeout);
    return _decode(res);
  }

  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final res = await _send(
        (client) => client.post(Uri.parse('$baseUrl$path'),
            headers: _headers(), body: jsonEncode(body)),
        'POST $path',
        timeout);
    return _decode(res);
  }

  /// A cold serverless start can take a few seconds; retry a few
  /// times (each attempt itself tries Cronet then dart:io).
  Future<AppConfig> fetchConfig() async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final data = await getJson('/api/config',
            timeout: const Duration(seconds: 60));
        return AppConfig.fromJson(data);
      } catch (e) {
        lastError = e;
        ErrorStore.report('config attempt ${attempt + 1}: $e');
        if (attempt < 2) await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
    throw lastError ?? const ApiException(0, 'network');
  }

  Future<MeResult> fetchMe() async {
    final data = await getJson('/api/me');
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    await cacheMe(me);
    return MeResult(me, (data['unread'] as num?)?.toInt() ?? 0);
  }

  Future<bool> checkUsername(String name) async {
    final data =
        await getJson('/api/auth/guest?name=${Uri.encodeQueryComponent(name)}');
    return data['available'] == true;
  }

  Future<(String, Me)> createGuest(String username, String avatar) async {
    final data = await postJson(
        '/api/auth/guest', {'username': username, 'avatar': avatar, 'lang': 'fa'});
    final token = (data['token'] ?? '').toString();
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    await setToken(token);
    await cacheMe(me);
    return (token, me);
  }

  Future<(String, Me)> login(String email, String password) async {
    final data = await postJson(
        '/api/auth/account', {'action': 'login', 'email': email, 'password': password});
    final token = (data['token'] ?? '').toString();
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    await setToken(token);
    await cacheMe(me);
    return (token, me);
  }

  Future<int> onlineCount() async {
    final data = await getJson('/api/online-count');
    return (data['count'] as num?)?.toInt() ?? 0;
  }

  Future<DailyStatus> dailyStatus() async {
    final data = await getJson('/api/daily');
    return DailyStatus.fromJson(data);
  }

  /// Returns (coins granted, stage, item id or null).
  Future<(int, int, String?)> claimDaily() async {
    final data = await postJson('/api/daily', {});
    return (
      (data['coins'] as num?)?.toInt() ?? 0,
      (data['stage'] as num?)?.toInt() ?? 0,
      data['item']?.toString(),
    );
  }

  Future<void> cacheMe(Me me) async {
    await prefs.setString(_meKey, jsonEncode(me.toCacheJson()));
  }

  Me? readCachedMe() {
    final raw = prefs.getString(_meKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return Me.fromJson(decoded);
    } catch (_) {
      return null;
    }
    return null;
  }
}

/// Persian messages for server error codes (mirrors web i18n fa strings).
String errorFa(String code) {
  if (code.startsWith('network')) return 'اتصال اینترنت برقرار نیست';
  switch (code) {
    case 'name_taken':
      return 'این نام کاربری گرفته شده است';
    case 'name_length':
      return 'بین ۳ تا ۱۶ نویسه باشد';
    case 'name_chars':
      return 'فقط حرف، عدد و _ مجاز است';
    case 'name_offensive':
      return 'این نام مجاز نیست';
    case 'bad_avatar':
      return 'آواتار انتخاب‌شده معتبر نیست';
    case 'bad_credentials':
      return 'ایمیل یا رمز عبور اشتباه است';
    case 'email_taken':
      return 'این ایمیل قبلاً ثبت شده است';
    case 'already_claimed':
      return 'امروز جایزه‌ات رو گرفتی';
    case 'unauthorized':
      return 'نشست شما تمام شده است؛ دوباره وارد شوید';
    default:
      return 'خطایی رخ داد؛ دوباره تلاش کنید';
  }
}
