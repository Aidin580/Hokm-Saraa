import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
///   flutter build apk --dart-define=API_URL=https://hokm-saraa.onrender.com
class ApiClient {
  final String baseUrl;
  final SharedPreferences prefs;
  final http.Client _httpClient;

  ApiClient({required this.prefs, String? baseUrl, http.Client? httpClient})
      : baseUrl = _trimSlash(
            baseUrl ?? const String.fromEnvironment('API_URL',
                defaultValue: 'https://hokm-saraa.onrender.com')),
        _httpClient = httpClient ?? _createHttpClient();

  /// HTTP client with a DNS-over-HTTPS connection factory.
  ///
  /// Some ISPs (notably in Iran) poison/blackhole system-DNS answers
  /// for `*.onrender.com`, so dart:io hangs while Chrome (built-in
  /// DoH) connects instantly — and Cronet, which uses system DNS,
  /// hangs too. Resolve the API host via Cloudflare/Google DoH
  /// (pinned IPs, correct SNI) and connect to the real address;
  /// dart:io still performs TLS with the proper SNI/cert.
  static http.Client _createHttpClient() {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..connectionFactory = _connectViaDoH;
    return IOClient(client);
  }

  static final Map<String, ({List<InternetAddress> addrs, DateTime at})>
      _dnsCache = {};

  static Future<ConnectionTask<Socket>> _connectViaDoH(
      Uri url, String? proxyHost, int? proxyPort) async {
    final host = url.host;
    final port =
        url.hasPort ? url.port : (url.scheme == 'https' ? 443 : 80);
    var addrs = _dnsCache[host]?.addrs;
    final cachedAt = _dnsCache[host]?.at;
    if (addrs == null ||
        cachedAt == null ||
        DateTime.now().difference(cachedAt) > const Duration(minutes: 10)) {
      addrs = await _resolveViaDoH(host);
      if (addrs.isNotEmpty) {
        _dnsCache[host] = (addrs: addrs, at: DateTime.now());
      }
    }
    if (addrs == null || addrs.isEmpty) {
      addrs = await InternetAddress.lookup(host);
    }
    Object? lastError;
    for (final addr in addrs) {
      try {
        final task = Socket.startConnect(addr, port,
            timeout: const Duration(seconds: 10));
        await task.socket;
        return task;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? SocketException('no address for $host');
  }

  static Future<List<InternetAddress>> _resolveViaDoH(String host) async {
    final viaCloudflare =
        await _doHQuery('cloudflare-dns.com', '1.1.1.1', '/dns-query', host);
    if (viaCloudflare.isNotEmpty) return viaCloudflare;
    return _doHQuery('dns.google', '8.8.8.8', '/resolve', host);
  }

  static Future<List<InternetAddress>> _doHQuery(
      String dohHost, String dohIp, String path, String name) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..connectionFactory = (Uri url, String? proxyHost, int? proxyPort) async =>
          Socket.startConnect(dohIp, 443,
              timeout: const Duration(seconds: 10));
    try {
      final req = await client
          .getUrl(Uri.parse('https://$dohHost$path?name=$name&type=A'));
      req.headers.set('accept', 'application/dns-json');
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return const [];
      final answers = decoded['Answer'];
      if (answers is! List) return const [];
      final out = <InternetAddress>[];
      for (final a in answers) {
        if (a is Map && a['data'] != null) {
          try {
            out.add(InternetAddress(a['data'].toString()));
          } catch (_) {
            // CNAME target etc. — skip non-IP answers.
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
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
    final http.Response res;
    try {
      res = await _httpClient
          .get(Uri.parse('$baseUrl$path'), headers: _headers())
          .timeout(timeout);
    } on TimeoutException catch (e) {
      ErrorStore.report('GET $path timeout: $e');
      throw const ApiException(0, 'network');
    } catch (e) {
      ErrorStore.report('GET $path failed: $e');
      throw const ApiException(0, 'network');
    }
    return _decode(res);
  }

  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final http.Response res;
    try {
      res = await _httpClient
          .post(Uri.parse('$baseUrl$path'),
              headers: _headers(), body: jsonEncode(body))
          .timeout(timeout);
    } on TimeoutException catch (e) {
      ErrorStore.report('POST $path timeout: $e');
      throw const ApiException(0, 'network');
    } catch (e) {
      ErrorStore.report('POST $path failed: $e');
      throw const ApiException(0, 'network');
    }
    return _decode(res);
  }

  /// The free Render instance may need ~50s to wake up from sleep;
  /// retry a few times with a fresh connection each time.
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
  switch (code) {
    case 'network':
      return 'اتصال اینترنت برقرار نیست';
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
