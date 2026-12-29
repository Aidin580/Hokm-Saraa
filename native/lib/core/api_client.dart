import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_store.dart';
import 'models.dart';
import 'strings.dart';

/// Mirrors web APP_VERSION (src/lib/client.ts).
///
/// The installed build's real `versionName` overwrites this at startup
/// (UpdateService.syncAppVersion in main), so the literal below is only the
/// fallback for the first frame and for non-Android runs. It must stay in the
/// same order of magnitude as the store version: the server derives
/// `updateRequired` from the `x-app-version` header (/api/config).
String appVersion = '1.7.0';

class ApiException implements Exception {
  final int status;
  final String code;
  final Map<String, dynamic> data;
  ApiException(this.status, this.code, [this.data = const {}]);

  bool get isNetwork => status == 0;

  @override
  String toString() => 'ApiException($status, $code)';
}

class MeResult {
  final Me me;
  final int unread;
  MeResult(this.me, this.unread);
}

/// HTTP client for the same backend the web app uses.
/// Base URL is baked in at build time:
///   flutter build apk --dart-define=API_URL=https://hokm-saraa.vercel.app
class ApiClient {
  final String baseUrl;
  final SharedPreferences prefs;
  List<http.Client> _clients;
  final bool _ownsClients;
  int _stackFailStreak = 0;

  ApiClient({required this.prefs, String? baseUrl, http.Client? httpClient})
      : baseUrl = _trimSlash(
            baseUrl ?? String.fromEnvironment('API_URL',
                defaultValue: 'https://hokm-saraa.vercel.app')),
        _clients =
            httpClient != null ? [httpClient] : _createClients(),
        _ownsClients = httpClient == null;

  /// Realtime WebSocket endpoint for live matches.
  /// `--dart-define=WS_URL=wss://...` wins; otherwise derive
  /// wss/ws from the API base and append /ws (only correct when
  /// the realtime server shares the API host). Connection failure
  /// is harmless: the match screen falls back to HTTP polling.
  String get wsUrl {
    // The Render endpoint is the default (not just a CI define):
    // a vc103 device log proved the define can go missing, which
    // silently fell through to deriving a Vercel URL that can
    // never upgrade — every match then ran on HTTP polling.
    final env = String.fromEnvironment('WS_URL',
        defaultValue: 'wss://hokm-realtime.onrender.com/ws');
    if (env.isNotEmpty) return env;
    final u = Uri.parse(baseUrl);
    final scheme = u.scheme == 'https' ? 'wss' : 'ws';
    return u.replace(scheme: scheme, path: '${u.path}/ws').toString();
  }

  /// Two independent network stacks, tried in order per request:
  ///
  /// 1. Cronet — Chrome's own engine (TLS fingerprint, HTTP/2;
  ///    QUIC deliberately OFF — UDP handshakes hang for tens of
  ///    seconds on filtered/throttled networks, which stalled
  ///    every request). Browsers reach `*.vercel.app` fine from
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
        enableQuic: false,
        enableHttp2: true,
      );
      // closeEngine: true so a rebuilt stack's engine is released
      // with its client (see _noteStackFailure self-heal).
      clients.add(CronetClient.fromCronetEngine(engine, closeEngine: true));
    } catch (e) {
      ErrorStore.report('cronet init failed, io only: $e');
    }
    clients.add(IOClient(HttpClient()
      ..connectionTimeout = Duration(seconds: 15)));
    return clients;
  }

  /// Sends [op] via the network stacks. [parallelRace] (reads/GETs
  /// only): all stacks fire at once, first response wins — a
  /// hanging stack can't stall the request. Mutations (POST/PATCH,
  /// the default) run SEQUENTIALLY with a short grace budget on
  /// the first stack: they must never be submitted twice
  /// concurrently (racing them double-submitted daily claims and
  /// card plays and piled up transaction locks; v0.9.6 bug). Any
  /// HTTP status counts as success here; [_decode] handles server
  /// errors. Total failure throws ApiException(0) with the last
  /// error so the boot screen shows the real cause.
  Future<http.Response> _send(
      Future<http.Response> Function(http.Client client) op,
      String label,
      Duration timeout,
      {bool parallelRace = false}) async {
    final perTry = timeout > Duration(seconds: 25)
        ? Duration(seconds: 25)
        : timeout;
    if (parallelRace && _clients.length > 1) {
      final completer = Completer<http.Response>();
      var failures = 0;
      for (final client in _clients) {
        op(client).timeout(perTry).then((res) {
          if (!completer.isCompleted) {
            _noteStackSuccess();
            completer.complete(res);
          }
        }).catchError((Object e) {
          failures++;
          if (failures == _clients.length && !completer.isCompleted) {
            _noteStackFailure('$label failed on all stacks', e);
            completer.completeError(
                ApiException(0, 'network', {'detail': '$e'}));
          }
        });
      }
      return completer.future;
    }
    Object? lastError;
    for (var i = 0; i < _clients.length; i++) {
      // First stack gets a short grace budget so a hanging
      // handshake can't eat the whole timeout before fallback.
      final budget = i == 0 && perTry > const Duration(seconds: 3)
          ? const Duration(seconds: 3)
          : perTry;
      try {
        final res = await op(_clients[i]).timeout(budget);
        _noteStackSuccess();
        return res;
      } catch (e) {
        lastError = e;
      }
    }
    _noteStackFailure(label, lastError);
    throw ApiException(0, 'network', {'detail': '$lastError'});
  }

  /// Records a total (all-stacks) failure. Two in a row rebuilds
  /// the HTTP stacks from scratch: a wedged Cronet engine (seen
  /// after NAT/link drops) otherwise fails every request for the
  /// rest of the process lifetime, and with the io stack blocked
  /// too that is a permanent "retrying… with full bars" freeze.
  /// Injected clients are never rebuilt.
  void _noteStackFailure(String label, Object? error) {
    ErrorStore.report('$label failed: $error');
    if (!_ownsClients) return;
    _stackFailStreak++;
    if (_stackFailStreak >= 2) rebuildStacks();
  }

  void _noteStackSuccess() => _stackFailStreak = 0;

  /// Throws the HTTP stacks away and builds fresh ones (new
  /// Cronet engine + io client). The match screen's rescue
  /// watchdog calls this directly when nothing has landed for
  /// 20s; _noteStackFailure calls it after 2 straight all-stack
  /// failures. Injected clients are never rebuilt.
  void rebuildStacks() {
    if (!_ownsClients) return;
    _stackFailStreak = 0;
    final old = _clients;
    _clients = _createClients();
    for (final c in old) {
      try {
        c.close();
      } catch (_) {}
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
      throw ApiException(res.statusCode,
          (data['error'] ?? 'server_error').toString(), data);
    }
    return data;
  }

  Future<Map<String, dynamic>> getJson(String path,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final res = await _send(
        (client) =>
            client.get(Uri.parse('$baseUrl$path'), headers: _headers()),
        'GET $path',
        timeout,
        parallelRace: true);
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

  Future<Map<String, dynamic>> patchJson(
      String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final res = await _send(
        (client) => client.patch(Uri.parse('$baseUrl$path'),
            headers: _headers(), body: jsonEncode(body)),
        'PATCH $path',
        timeout);
    return _decode(res);
  }

  Future<void> clearSession() async {
    await prefs.remove(_tokenKey);
    await prefs.remove(_meKey);
  }

  // ---- Store / inventory ----
  Future<Map<String, dynamic>> storeState() => getJson('/api/store');
  Future<Map<String, dynamic>> storeAction(String action, String itemId) =>
      postJson('/api/store', {'action': action, 'itemId': itemId});

  // ---- Friends / profiles / history / notifications ----
  Future<Map<String, dynamic>> friendsState() => getJson('/api/friends');
  Future<Map<String, dynamic>> friendAction(String action, int publicId) =>
      postJson('/api/friends', {'action': action, 'publicId': publicId});
  Future<Map<String, dynamic>> profileOf(int publicId) =>
      getJson('/api/profile/$publicId');
  Future<Map<String, dynamic>> reportUser(
          int publicId, String category, String note) =>
      postJson('/api/report',
          {'publicId': publicId, 'category': category, 'note': note});
  Future<Map<String, dynamic>> history() => getJson('/api/history');
  Future<Map<String, dynamic>> notifications() => getJson('/api/notifications');
  Future<Map<String, dynamic>> markNotification(int id) =>
      postJson('/api/notifications', {'action': 'read', 'id': id});
  Future<Map<String, dynamic>> markAllNotifications() =>
      postJson('/api/notifications', {'action': 'readAll'});

  // ---- Leaderboard ----
  Future<Map<String, dynamic>> leaderboard(String cat, String kind) =>
      getJson('/api/leaderboard?cat=$cat&kind=$kind');

  // ---- Account / settings ----
  Future<Map<String, dynamic>> changeUsername(String name) =>
      postJson('/api/me/username', {'name': name});
  Future<Map<String, dynamic>> patchMe(Map<String, dynamic> body) =>
      patchJson('/api/me', body);
  Future<Map<String, dynamic>> linkAccount(String email, String password) =>
      postJson('/api/auth/account',
          {'action': 'link', 'email': email, 'password': password});
  Future<void> logout() async {
    try {
      await postJson('/api/auth/account', {'action': 'logout'});
    } catch (_) {
      // Best effort: local session is cleared either way.
    }
    await clearSession();
  }

  /// Permanent account deletion (server wipes the user + related rows).
  Future<void> deleteAccount(String? password) async {
    await postJson('/api/auth/account', {
      'action': 'delete',
      if (password != null) 'password': password,
    });
    await clearSession();
  }

  // ---- Lobby / online match ----
  Future<Map<String, dynamic>> lobbyState() => getJson('/api/lobby',
      timeout: const Duration(seconds: 12));
  Future<Map<String, dynamic>> lobbyAction(Map<String, dynamic> body) =>
      postJson('/api/lobby', body);
  /// Match polls use a short timeout: a hung poll must fail fast so
  /// the next 2s tick can retry instead of freezing the table for
  /// up to ~50s (both stacks at 25s) on a flaky connection.
  ///
  /// Conditional GET: when [etag] is sent the server answers 304
  /// (data null) if the view is unchanged — the common case for
  /// 2s polling while waiting for others. The returned etag is
  /// the freshest one to send next time.
  Future<({Map<String, dynamic>? data, String? etag})> matchView(
      int matchId, {String? etag}) async {
    final res = await _send(
        (client) => client.get(Uri.parse('$baseUrl/api/match/$matchId'),
            headers: {
              ..._headers(),
              if (etag != null && etag.isNotEmpty) 'if-none-match': etag,
            }),
        'GET /api/match/$matchId',
        const Duration(seconds: 10),
        parallelRace: true);
    final fresh = res.headers['etag'];
    if (res.statusCode == 304) {
      return (data: null, etag: fresh ?? etag);
    }
    final data = await _decode(res);
    return (data: data, etag: fresh);
  }
  Future<Map<String, dynamic>> matchAction(
          int matchId, Map<String, dynamic> body,
          {Duration timeout = const Duration(seconds: 12)}) =>
      // Plays race the server's turn deadline: cap the whole
      // submission at 12s (3s first-stack grace + fallback) so a
      // dying network fails fast and the poll resyncs, instead of
      // eating the full 25s per-stack budget past the deadline.
      // Chat passes a short timeout: it is cosmetic and must
      // never hold both stacks while a turn deadline burns.
      postJson('/api/match/$matchId', body, timeout: timeout);

  // ---- Offline entry fee / rewarded ads ----
  Future<Map<String, dynamic>> startOfflineFee(String id,
          {bool queued = false}) =>
      postJson('/api/offline', {'id': id, if (queued) 'queued': true});
  Future<Map<String, dynamic>> adStart(String placement) =>
      postJson('/api/ads', {'action': 'start', 'placement': placement});
  Future<Map<String, dynamic>> adComplete(String nonce) =>
      postJson('/api/ads', {'action': 'complete', 'nonce': nonce});

  /// A cold serverless start can take a few seconds; retry a few
  /// times (each attempt itself tries Cronet then dart:io).
  Future<AppConfig> fetchConfig() async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final data = await getJson('/api/config',
            timeout: Duration(seconds: 60));
        return AppConfig.fromJson(data);
      } catch (e) {
        lastError = e;
        ErrorStore.report('config attempt ${attempt + 1}: $e');
        if (attempt < 2) await Future<void>.delayed(Duration(seconds: 3));
      }
    }
    throw lastError ?? ApiException(0, 'network');
  }

  Future<MeResult> fetchMe() async {
    final data = await getJson('/api/me');
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    AppLang.syncFromServer(me.lang);
    await cacheMe(me);
    return MeResult(me, (data['unread'] as num?)?.toInt() ?? 0);
  }

  Future<bool> checkUsername(String name) async {
    final data =
        await getJson('/api/auth/guest?name=${Uri.encodeQueryComponent(name)}',
            timeout: Duration(seconds: 10));
    return data['available'] == true;
  }

  Future<(String, Me)> createGuest(String username, String avatar) async {
    final data = await postJson(
        '/api/auth/guest', {'username': username, 'avatar': avatar, 'lang': AppLang.code});
    final token = (data['token'] ?? '').toString();
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    AppLang.syncFromServer(me.lang);
    await setToken(token);
    await cacheMe(me);
    return (token, me);
  }

  Future<(String, Me)> login(String email, String password) async {
    final data = await postJson(
        '/api/auth/account', {'action': 'login', 'email': email, 'password': password});
    final token = (data['token'] ?? '').toString();
    final me = Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    AppLang.syncFromServer(me.lang);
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
  if (code.startsWith('network')) return s('err_network');
  switch (code) {
    case 'name_taken':
      return s('err_name_taken');
    case 'name_length':
      return s('err_name_length');
    case 'name_chars':
      return s('err_name_chars');
    case 'name_offensive':
      return s('err_name_offensive');
    case 'bad_avatar':
      return s('err_bad_avatar');
    case 'bad_credentials':
      return s('err_bad_credentials');
    case 'email_taken':
      return s('err_email_taken');
    case 'already_claimed':
      return s('err_already_claimed');
    case 'unauthorized':
      return s('err_unauthorized');
    case 'insufficient_coins':
      return s('err_insufficient_coins');
    case 'already_owned':
      return s('err_already_owned');
    case 'not_owned':
      return s('err_not_owned');
    case 'not_for_sale':
      return s('err_not_for_sale');
    case 'payments_disabled':
      return s('err_payments_disabled');
    case 'in_lobby':
      return s('err_in_lobby');
    case 'in_match':
      return s('err_in_match');
    case 'lobby_full':
      return s('err_lobby_full');
    case 'no_lobby':
      return s('err_no_lobby');
    case 'not_invited':
      return s('err_not_invited');
    case 'seat_taken':
      return s('err_seat_taken');
    case 'not_ready':
      return s('err_not_ready');
    case 'not_host':
      return s('err_not_host');
    case 'no_user':
      return s('err_no_user');
    case 'already_friends':
      return s('err_already_friends');
    case 'no_request':
      return s('err_no_request');
    case 'self':
      return s('err_self');
    case 'bad_email':
      return s('err_bad_email');
    case 'weak_password':
      return s('err_weak_password');
    case 'already_linked':
      return s('err_already_linked');
    case 'not_your_turn':
      return s('err_not_your_turn');
    case 'must_follow_suit':
      return s('err_must_follow_suit');
    case 'ai_control':
      return s('err_ai_control');
    case 'too_early':
      return s('err_too_early');
    case 'cannot_resume':
      return s('err_cannot_resume');
    case 'unstable_connection':
      return s('err_unstable_connection');
    case 'ad_daily_limit':
      return s('err_ad_daily_limit');
    case 'server_verification_required':
      return s('err_server_verification_required');
    default:
      return s('err_default');
  }
}
