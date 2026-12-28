import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:flutter/material.dart' hide Card;

import '../core/api_client.dart';
import '../core/error_store.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import '../widgets/dialogs.dart';
import '../widgets/game_background.dart';
import '../widgets/table.dart';
import '../widgets/ui_kit.dart';
import 'result_screen.dart';

/// Authoritative online match (web OnlineMatch): polls the server view
/// every 2 seconds (fetch-guarded), posts play/trump/chat/resume/leave
/// actions with actionIds, and shows the result 2.2s after it arrives.
class OnlineMatchScreen extends StatefulWidget {
  final ApiClient api;
  final int matchId;
  final Me? me;
  final AppConfig? cfg;
  final void Function(int publicId)? onProfile;
  final VoidCallback? onRewarded;
  final VoidCallback? onExitToHome;

  const OnlineMatchScreen({
    super.key,
    required this.api,
    required this.matchId,
    this.me,
    this.cfg,
    this.onProfile,
    this.onRewarded,
    this.onExitToHome,
  });

  @override
  State<OnlineMatchScreen> createState() => _OnlineMatchScreenState();
}

class _OnlineMatchScreenState extends State<OnlineMatchScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _view;
  PlayerView? _game;
  List<TableSeatInfo> _seats = const [];
  List<ChatMsg> _chat = const [];
  int _you = 0;
  int _skew = 0;
  int _turnStart = 0;
  int? _deadline;
  int? _tekDeadline; // server expiry of an open tek window (10s)
  bool _canResume = false;
  MatchResultData? _result;
  bool _finishing = false;
  int? _confirmingSince; // when matchDone-without-result was first seen
  bool _fetching = false;
  bool _pendingLoad = false;
  int _fetchGen = 0;
  int _fetchStartMs = 0;
  bool _leaving = false;
  bool _dead = false;
  // Connection watchdog: last successful poll (client clock) and
  // consecutive failures. Banners "retrying…" instead of silently
  // freezing the table when the network drops (the server-side
  // bots only advance while polls keep arriving).
  int _lastOkMs = 0;
  int _pollFails = 0;
  int _lastSeq = -1; // last applied server seq (monotonic guard)
  // Conditional polling (ETag): last matchView etag; a 304 means
  // the view is unchanged (cheaper than the full JSON every 2s).
  // _hasLiveView gates actions until the first network poll
  // confirms the restored snapshot.
  String? _etag;
  bool _hasLiveView = false;

  Timer? _poll;
  Timer? _nowTimer;
  Timer? _finishTimer;
  Timer? _retryTimer;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  bool _wasOffline = false; // connectivity edge (see initState)
  bool _acting = false; // an action was sent and is unconfirmed
  int _actSeq = -1; // server seq when the current action was sent
  int _actSentMs = 0; // wall-clock of the send (lock fallback)
  Timer? _actLockTimer; // hard fallback release for the lock
  // Tek-family actions (declare/pass/give) bypass the play lock
  // and get one automatic resend if their send vanishes into a
  // half-open socket (see _resendPendingTek).
  Map<String, dynamic>? _pendingTek;
  String? _pendingTekType;
  int _pendingTekSeq = -1;
  bool _pendingTekResent = false;
  // Realtime socket (preferred transport; HTTP polling remains
  // the fallback whenever the socket is down).
  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  bool _wsLive = false;
  bool _wsConnecting = false;
  bool _wsWant = true;
  int _wsRetryDelayMs = 1000;
  Timer? _wsRetryTimer;
  Timer? _actSafetyTimer;
  Timer? _wsPing;
  int _lastPongMs = 0; // last WS frame of any kind (liveness)
  // Quick-chat send coalescing: one POST in flight max, taps
  // while busy keep only the latest phrase (see _sendChat).
  bool _chatSending = false;
  String? _chatQueued;
  int _seqDrops = 0; // consecutive seq-guard drops (resync at 5)
  int _lastRescueMs = 0; // last connection-rescue ladder run
  int _nowMs = DateTime.now().millisecondsSinceEpoch;
  // Published every 100ms WITHOUT setState: the drain overlays and
  // the stale/confirming pills listen to it locally, so the whole
  // screen (table included) no longer rebuilds 10x/second.
  final ValueNotifier<int> _nowN =
      ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);
  int _seqChangedMs = 0; // last time the server seq advanced
  final _rng = Random();

  String _actionId() =>
      '${DateTime.now().millisecondsSinceEpoch}${_rng.nextInt(1296).toRadixString(36)}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Network-regain listener: the moment connectivity comes back
    // (Wi-Fi↔data handover etc.), poll immediately instead of
    // waiting for the next 1s tick through the retry chain.
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      if (!mounted) return;
      final hasNet = results.any((r) => r != ConnectivityResult.none);
      // Fire only on the offline-to-online edge: radios flap
      // through several intermediate states on lossy mobile
      // networks, and a load per flap piles up hanging GETs
      // competing with the play POST.
      if (hasNet && _wasOffline) {
        _wsRetryDelayMs = 1000;
        _wsConnect();
        unawaited(_load());
      }
      _wasOffline = !hasNet;
    }, onError: (Object _) {});
    _lastOkMs = DateTime.now().millisecondsSinceEpoch;
    _seqChangedMs = _lastOkMs;
    _restoreSnapshot();
    _load();
    _poll = Timer.periodic(const Duration(milliseconds: 1000), (_) {
      // Socket live: views arrive pushed. Poll only as a safety
      // net (auth death / missed push) when nothing landed lately;
      // when the socket is down this stays the transport.
      // Exception: while the AI covers MY seat (left / disconnect /
      // afk), keep polling regardless — every poll is a heartbeat
      // for my seat server-side, and 3 stable beats unlock the
      // take-back button / auto-restore. Suppressing polls here
      // starved that counter indefinitely on WS-live returns
      // (device report Dec 28: no reclaim button, endless
      // disconnect/retry banner).
      final mySeatAi = _you < _seats.length && _seats[_you].ai;
      if (_wsLive &&
          !mySeatAi &&
          DateTime.now().millisecondsSinceEpoch - _lastOkMs < 15000) {
        return;
      }
      unawaited(_load());
    });
    _nowTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      // Fetch watchdog: a poll can hang inside the HTTP stack far
      // past its timeout on flaky networks, and the _fetching
      // guard would then freeze the table for tens of seconds
      // (bots appear stopped). Abandon the stale fetch at 8s
      // (generation-guarded; the seq guard drops its late view)
      // and poll again immediately.
      if (_fetching &&
          DateTime.now().millisecondsSinceEpoch - _fetchStartMs > 8000) {
        _fetchGen++;
        _fetching = false;
        _pendingLoad = false;
        unawaited(_load());
        return;
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      // Half-open socket: frames stopped but no close arrived.
      // Declare it dead so HTTP resync + reconnect take over.
      if (_wsLive && _lastPongMs > 0 && nowMs - _lastPongMs > 12000) {
        _wsGone();
        unawaited(_load());
      }
      // Connection rescue ladder: NOTHING has landed for 20s
      // (socket silent AND polls failing — the wedged-stacks
      // freeze). Rebuild the HTTP stacks, drop/reconnect the
      // socket, resync immediately. Repeats every 20s until
      // something lands; a healthy table never triggers it.
      if (_lastOkMs > 0 &&
          nowMs - _lastOkMs > 20000 &&
          nowMs - _lastRescueMs > 20000) {
        _lastRescueMs = nowMs;
        _wsRetryDelayMs = 1000;
        widget.api.rebuildStacks();
        if (_wsLive) {
          _wsGone();
        } else {
          _wsConnect();
        }
        unawaited(_load());
      }
      // Seq stagnation: polls may keep completing (304s) while the
      // server view never advances (bots starved behind a socket
      // whose heartbeat stopped landing). _lastOkMs stays fresh,
      // so neither the stale pill nor the rescue ladder would ever
      // fire and the table sits frozen. Bust the etag + rebuild
      // the stacks; repeats at most every 20s.
      final gNow = _game;
      if (gNow != null &&
          !_awaitingMe(gNow) &&
          (gNow.phase == Phase.play || gNow.phase == Phase.trump) &&
          _seqChangedMs > 0 &&
          nowMs - _seqChangedMs > 25000 &&
          nowMs - _lastRescueMs > 20000) {
        _lastRescueMs = nowMs;
        _wsRetryDelayMs = 1000;
        widget.api.rebuildStacks();
        if (_wsLive) {
          _wsGone();
        } else {
          _wsConnect();
        }
        unawaited(_load(bustEtag: true));
      }
      _nowMs = nowMs;
      _nowN.value = nowMs;
    });
    _wsConnect();
    // App-level WS ping every 5s: the server answers pong, so a
    // half-open socket (NAT drop with no FIN) is detected within
    // ~12s by the watchdog in _nowTimer — even between actions,
    // where the post-action safety timer never runs.
    _wsPing = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_wsLive) return;
      try {
        _ws?.sink.add('{"type":"ping"}');
      } catch (_) {
        _wsGone();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the foreground after a background dip: resync right
    // away (the OS may have throttled the periodic poll).
    if (state == AppLifecycleState.resumed) {
      _wsConnect();
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connSub?.cancel();
    _wsWant = false;
    _wsRetryTimer?.cancel();
    _actSafetyTimer?.cancel();
    _actLockTimer?.cancel();
    _wsPing?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    _poll?.cancel();
    _nowTimer?.cancel();
    _nowN.dispose();
    _finishTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  // ---- realtime socket transport ----

  void _wsConnect() {
    if (!_wsWant || _wsLive || _wsConnecting || _dead || _leaving) return;
    final token = widget.api.token;
    if (token == null || token.isEmpty) {
      _wsBackoff();
      return;
    }
    _wsConnecting = true;
    try {
      final uri = Uri.parse(
          '${widget.api.wsUrl}?token=${Uri.encodeQueryComponent(token)}&matchId=${widget.matchId}');
      final ch = WebSocketChannel.connect(uri);
      _ws = ch;
      _wsSub = ch.stream.listen(
        _onWsData,
        onError: (Object _) => _wsGone(),
        onDone: _wsGone,
        cancelOnError: true,
      );
      // A handshake that never answers must not pin the state
      // machine in "connecting" forever: drop it and back off
      // (HTTP polling covers the match meanwhile).
      Timer(const Duration(seconds: 10), () {
        if (mounted && _wsConnecting && !_wsLive) {
          try {
            ch.sink.close();
          } catch (_) {}
          _wsGone();
        }
      });
    } catch (_) {
      _wsConnecting = false;
      _wsBackoff();
    }
  }

  void _wsBackoff() {
    if (!_wsWant || _dead || _leaving) return;
    _wsRetryTimer?.cancel();
    final d = _wsRetryDelayMs;
    _wsRetryDelayMs = min(15000, _wsRetryDelayMs * 2);
    _wsRetryTimer =
        Timer(Duration(milliseconds: d + _rng.nextInt(250)), _wsConnect);
  }

  void _wsGone() {
    if (!mounted) return;
    _wsLive = false;
    _wsConnecting = false;
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _ws?.sink.close();
    } catch (_) {}
    _ws = null;
    // HTTP polling resumes by itself (the poll timer checks
    // _wsLive); retry the socket with backoff in the background.
    _wsBackoff();
  }

  void _onWsData(dynamic raw) {
    if (!mounted || raw is! String) return;
    _lastPongMs = DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    final type = m['type'];
    if (type == 'view') {
      _wsConnecting = false;
      _wsLive = true;
      _wsRetryDelayMs = 1000;
      final view = m['view'];
      if (view is Map) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final vm = Map<String, dynamic>.from(view);
        // Any pushed view proves the path is alive, even if the
        // seq guard drops it below.
        _lastOkMs = now;
        _pollFails = 0;
        try {
          setState(() => _applyView(vm, now, now));
          _etag = (m['etag'] as String?) ?? _etag;
          _hasLiveView = true;
          _saveSnapshot(vm);
        } catch (e) {
          // A view that fails to apply must not silently freeze the
          // table: report it and resync over the HTTP path.
          ErrorStore.report('ws applyView: $e');
          unawaited(_load());
        }
      }
    } else if (type == 'error') {
      // Action-level rejection (wrong turn, bad card, rate limit):
      // mirror the HTTP path — sound for client errors, then
      // resync so the table converges on the server truth.
      final status = (m['status'] as num?)?.toInt() ?? 0;
      if (status != 0 && status < 500) GameAudio.error();
      unawaited(_load());
    } else if (type == 'closing') {
      _wsGone();
    } else if (type == 'pong') {
      // Ping watchdog answered. Stamp liveness proper: while the
      // socket is live, HTTP polls are suppressed, so on the local
      // player's own turn (server legitimately idle, no views
      // pushed) the 5s pongs are the only proof of life — without
      // this the stale banner fired ~6s into every think.
      _lastOkMs = DateTime.now().millisecondsSinceEpoch;
      _pollFails = 0;
    } else if (type == 'ack') {
      // Any server frame proves the socket is alive end-to-end;
      // stamp liveness so the _act safety timer (which watches
      // for silence after a send) stays quiet on healthy paths.
      _lastOkMs = DateTime.now().millisecondsSinceEpoch;
      _actSafetyTimer?.cancel();
    }
    // The fresh view the server broadcasts right after acking
    // reconciles the table (and the optimistic hand removal).
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(milliseconds: 900), _load);
  }

  // True while the SERVER is waiting on the local player (their
  // trump pick, their card, or a tek decision): silence then is
  // normal, never a dead connection — the stale banner and the
  // seq-stagnation rescue must stay quiet in that window (device
  // report: the "connecting" banner fired seconds into every
  // own turn).
  bool _awaitingMe(PlayerView g) {
    if (g.phase == Phase.trump) return g.hakem == _you;
    if (g.phase == Phase.play) {
      return g.turn == _you || g.tekStage != null;
    }
    return false;
  }

  Future<void> _load({bool bustEtag = false}) async {
    if (_fetching) {
      // A poll is already in flight (it may predate the action
      // that prompted this load) — queue one more pass so the
      // freshest state still lands right after it instead of
      // waiting for the next tick.
      _pendingLoad = true;
      return;
    }
    if (_dead || _leaving) return;
    final gen = ++_fetchGen;
    _fetching = true;
    _fetchStartMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final res = await widget.api
          .matchView(widget.matchId, etag: bustEtag ? null : _etag);
      final t1 = DateTime.now().millisecondsSinceEpoch;
      if (!mounted) return;
      final r = res.data;
      if (r == null) {
        // 304 Not Modified: view unchanged since the last poll
        // (the server heartbeat still ran first). Refresh the
        // watchdog clocks so the table never looks stale, and
        // confirm any restored snapshot is current.
        setState(() {
          _lastOkMs = t1;
          _pollFails = 0;
          _hasLiveView = true;
        });
        // 304 = server view unchanged: our action was either
        // already confirmed via WS (lock released in _applyView)
        // or silently rejected — release after a grace window.
        if (_acting && t1 - _actSentMs > 1200) {
          _acting = false;
          _actLockTimer?.cancel();
        }
        return;
      }
      _etag = res.etag ?? _etag;
      // Connectivity clocks reset on ANY successful response —
      // even if _applyView drops this view via its seq guard. A
      // stuck _pollFails would otherwise banner "retrying"
      // forever while healthy 200s stream in.
      _lastOkMs = t1;
      _pollFails = 0;
      setState(() => _applyView(r, t0, t1));
      _hasLiveView = true;
      _saveSnapshot(r);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 403 || e.status == 404) {
        _dead = true;
        widget.api.prefs.remove(_snapKey);
        toastErr(errorFa(e.code));
        _goHome();
      } else {
        // network/server errors: keep the last view, mark the poll
        // failed (shows the reconnect banner) and retry quickly
        // instead of waiting for the next 2s tick.
        ErrorStore.report(
            'poll matchView failed: ApiException(${e.status}, ${e.code})');
        _pollFails++;
        _scheduleRetry();
      }
    } catch (e) {
      // status-0 network errors: same watchdog path as above.
      if (mounted) {
        ErrorStore.report('poll matchView failed: $e');
        _pollFails++;
        _scheduleRetry();
      }
    } finally {
      // Generation guard: a watchdog-abandoned fetch finishing
      // late must not clear the newer fetch's flag.
      if (gen == _fetchGen) {
        _fetching = false;
        if (_pendingLoad) {
          _pendingLoad = false;
          unawaited(_load());
        }
      }
    }
  }

  /// Applies a match view (live poll or restored snapshot) to the
  /// screen state. [live] views also refresh the skew/watchdog
  /// clocks; snapshots skip those (their serverNow is stale) and
  /// actions stay blocked until a live poll confirms them.
  void _applyView(Map<String, dynamic> r, int t0, int t1,
      {bool live = true}) {
    final gameMap = r['game'] is Map
        ? Map<String, dynamic>.from(r['game'] as Map)
        : null;
    final seq =
        gameMap == null ? null : ((gameMap['seq'] as num?)?.toInt() ?? 0);
    // Ignore out-of-order poll responses: a slow request can land
    // after a newer one and would otherwise rewind the table
    // (trump badge re-pops, sounds repeat, animations replay).
    if (seq != null && _game != null && seq < _lastSeq) {
      // Drop out-of-order views — but if the server stays behind
      // our guard five times running, the guard itself is wedged
      // (its seq ran ahead somehow) and would freeze the table
      // forever. Trust the server and resync.
      if (++_seqDrops < 5) return;
      _seqDrops = 0;
    } else {
      _seqDrops = 0;
    }
    final prevSeq = _lastSeq;
    if (seq != null) _lastSeq = seq;
    if (live && seq != null && seq != prevSeq) _seqChangedMs = t1;
    final seats = <TableSeatInfo>[
      for (final e in (r['seats'] as List? ?? const []))
        if (e is Map) _parseSeat(Map<String, dynamic>.from(e)),
    ];
    final chat = <ChatMsg>[
      for (final e in (r['chat'] as List? ?? const []))
        if (e is Map)
          ChatMsg(
            (e['id'] as num?)?.toInt() ?? 0,
            (e['seat'] as num?)?.toInt() ?? 0,
            '${e['code'] ?? ''}',
          ),
    ];
    if (live) {
      _lastOkMs = t1;
      _pollFails = 0;
      _skew = ((r['serverNow'] as num?)?.toInt() ?? t1) - ((t0 + t1) ~/ 2);
      // Release the action lock once the server truth lands:
      // either the view advanced past our send (play confirmed)
      // or enough time passed that this is a rejection resync
      // (the played card returns via the view replace below).
      if (_acting &&
          (seq == null || seq > _actSeq || t1 - _actSentMs > 1200)) {
        _acting = false;
        _actLockTimer?.cancel();
      }
      // A tek action is settled once the view advances past its
      // send (confirmed, or superseded by the stage moving on).
      if (_pendingTek != null && seq != null && seq > _pendingTekSeq) {
        _pendingTek = null;
        _pendingTekType = null;
        _pendingTekResent = false;
      }
    }
    _view = r;
    _game = gameMap == null ? null : _parseView(gameMap);
    if (seats.length == 4) _seats = seats;
    _chat = chat;
    _you = (r['you'] as num?)?.toInt() ?? 0;
    _turnStart = (r['turnStart'] as num?)?.toInt() ?? 0;
    _deadline = (r['deadline'] as num?)?.toInt();
    _tekDeadline = (r['tekDeadline'] as num?)?.toInt();
    _canResume = r['canResume'] == true;
    if (r['result'] != null && !_finishing) {
      _finishing = true;
      final result = MatchResultData.fromJson(r['result']);
      _finishTimer = Timer(const Duration(milliseconds: 2200), () {
        if (!mounted) return;
        setState(() => _result = result);
      });
    }
    // Settlement watchdog: server on matchDone but no result yet
    // (settlement failing server-side) — timestamp it so the UI
    // can offer an escape hatch instead of spinning forever.
    if (_game?.phase == Phase.matchDone && r['result'] == null && !_finishing) {
      _confirmingSince ??= t1;
    } else {
      _confirmingSince = null;
    }
  }

  String get _snapKey => 'hs_snap_${widget.matchId}';

  /// Persists the latest live view (+etag) so rejoining the match
  /// paints instantly instead of spinning until the first poll.
  void _saveSnapshot(Map<String, dynamic> r) {
    unawaited(widget.api.prefs.setString(
        _snapKey,
        jsonEncode(<String, dynamic>{
          'at': DateTime.now().millisecondsSinceEpoch,
          'etag': _etag,
          'view': r,
        })));
  }

  /// Restores the last live view (max 15 min old) for an instant
  /// first paint. Actions remain blocked (see [_hasLiveView])
  /// until [_load] confirms it against the server.
  void _restoreSnapshot() {
    try {
      final raw = widget.api.prefs.getString(_snapKey);
      if (raw == null) return;
      final snap = jsonDecode(raw);
      if (snap is! Map<String, dynamic>) return;
      final at = (snap['at'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - at > 15 * 60 * 1000) {
        return;
      }
      final view = snap['view'];
      if (view is! Map) return;
      _etag = snap['etag'] as String?;
      final now = DateTime.now().millisecondsSinceEpoch;
      _applyView(Map<String, dynamic>.from(view), now, now, live: false);
    } catch (_) {
      // Corrupt/stale snapshot: ignore — the live poll fills in.
    }
  }

  void _goHome() {
    widget.onExitToHome?.call();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _act(Map<String, dynamic> body) async {
    // Until the first live poll confirms the restored snapshot,
    // acting on it could send stale moves — drop silently (the
    // confirming poll lands within one 2s tick).
    if (!_hasLiveView) return;
    final type = body['type'] as String? ?? '';
    final isTek = type == 'tek' || type == 'tek_pass' || type == 'tek_give';
    // One play in flight at a time: a second tap while the POST
    // is still landing would submit a duplicate play with a fresh
    // actionId and waste the seconds the first one needs.
    // Tek-family actions BYPASS this lock: they are stage-gated
    // and safe to repeat server-side, while the lock can be held
    // for seconds by a crawling play POST on a bad network —
    // long enough to silently eat a whole 10s tek window (the
    // declare/give taps dropped, then the timer expired).
    if (_acting && !isTek) return;
    if (!isTek) {
      _acting = true;
      // The lock spans until the confirming view lands (released
      // in _applyView / the 304 path / the fallback timers below).
      // Releasing it at socket-send let rapid extra taps inside
      // the flight window fire duplicate plays; their optimistic
      // hand removals + error-frame resyncs splashed ghost cards
      // across the felt. Anchors: seq at send time + wall-clock.
      _actSeq = _lastSeq;
      _actSentMs = DateTime.now().millisecondsSinceEpoch;
      _actLockTimer?.cancel();
      _actLockTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _acting = false);
      });
    } else {
      // Track for the half-open-socket resend; a same-type re-tap
      // reuses the actionId so the server dedupes the duplicate.
      final reuse = _pendingTek != null && _pendingTekType == type;
      if (!reuse) _pendingTekResent = false;
      final aid = reuse
          ? ((_pendingTek!['actionId'] as String?) ?? _actionId())
          : _actionId();
      body = {...body, 'actionId': aid};
      _pendingTek = body;
      _pendingTekType = type;
      _pendingTekSeq = _lastSeq;
    }
    // Optimistic hand: a played card leaves the fan immediately,
    // even while its POST crawls on a bad network; the next poll
    // reconciles (and restores the card if the server rejected
    // the play). No more guessing what got played.
    if (body['type'] == 'play' && _game != null) {
      final cardId = body['card'] as String?;
      if (cardId != null) {
        setState(() => _game!.hand.removeWhere((c) => c.id == cardId));
      }
    }
    // Preferred transport: the realtime socket. The server
    // broadcasts the fresh view right after acking; if that push
    // never lands, a safety timer resyncs over HTTP.
    if (_wsLive && _ws != null) {
      try {
        final aid = (body['actionId'] as String?) ?? _actionId();
        _ws!.sink.add(jsonEncode({
          'type': 'action',
          'actionId': aid,
          'body': {...body, 'actionId': aid},
        }));
        // _acting stays set until the confirming view is applied
        // (see _applyView) — not merely until the socket accepts
        // the frame; that gap is exactly the duplicate-play window.
        _actSafetyTimer?.cancel();
        final sentAtLiveness = _lastOkMs;
        _actSafetyTimer = Timer(const Duration(seconds: 4), () async {
          // Silence since the send = half-open socket (mobile NAT
          // ate the connection; no close event will ever come).
          // Drop it, reconnect, and resync over HTTP so the card
          // truthfully returns to the fan instead of vanishing.
          // A tek action sent into the dead socket gets one
          // automatic resend after the resync if its stage is
          // still actionable (see _resendPendingTek).
          if (!mounted || _lastOkMs > sentAtLiveness) return;
          if (_wsLive) _wsGone();
          await _load();
          if (!mounted) return;
          _resendPendingTek();
        });
        return;
      } catch (_) {
        // Socket died mid-send: fall through to the HTTP path.
        _wsGone();
      }
    }
    try {
      await widget.api.matchAction(widget.matchId, {
        ...body,
        'actionId': (body['actionId'] as String?) ?? _actionId(),
      });
    } on ApiException catch (e) {
      if (!e.isNetwork) GameAudio.error();
    } catch (_) {
      // network errors swallowed (web behavior)
    }
    // Lock release happens in _applyView once this _load lands
    // the server truth (or the fallback timers fire) — not here,
    // where only our own send completing is known.
    await _load();
  }

  /// Quick chat gets its OWN send path and never shares the play
  /// lock: routing it through [_act] silently dropped every chat
  /// tap inside the post-play lock window (up to 5s), and a chat
  /// sent into a half-open socket vanished with no retry (only
  /// tek actions resend). HTTP-first rides the provably-live
  /// transport (the 1s poll uses it); the socket is the fallback.
  /// The server rate-limits chat to one per 1.5s per seat, so a
  /// single send can never double-deliver.
  Future<void> _sendChat(String code) async {
    if (_dead || _leaving) return;
    // Coalesce spam: at most ONE chat POST in flight; taps while
    // busy keep only the LATEST phrase. Each uncoalesced POST can
    // hold both HTTP stacks for up to ~15s (3s first-stack grace
    // + 12s fallback); a spam burst saturated the connection
    // pools so polls/plays starved — the turn view never landed,
    // cards stayed disabled, and the server timed the turn over
    // to the bot (device report). Chat also gets a short 4s
    // timeout: it is cosmetic and must fail fast.
    if (_chatSending) {
      _chatQueued = code;
      return;
    }
    _chatSending = true;
    var current = code;
    try {
      while (true) {
        try {
          await widget.api.matchAction(widget.matchId, {
            'type': 'chat',
            'code': current,
            'actionId': _actionId(),
          }, timeout: const Duration(seconds: 4));
          // Pull the fresh view now so the server bubble lands (and
          // replaces the optimistic echo) without waiting a poll tick.
          if (mounted) unawaited(_load());
        } catch (_) {
          // HTTP unreachable: fall back to the realtime socket.
          if (_wsLive && _ws != null) {
            try {
              final aid = _actionId();
              _ws!.sink.add(jsonEncode({
                'type': 'action',
                'actionId': aid,
                'body': {'type': 'chat', 'code': current, 'actionId': aid},
              }));
            } catch (_) {
              _wsGone();
            }
          }
        }
        final next = _chatQueued;
        _chatQueued = null;
        if (next == null || !mounted || _dead || _leaving) break;
        current = next;
      }
    } finally {
      _chatSending = false;
    }
  }

  /// One automatic resend for a tek-family action whose send
  /// vanished into a half-open socket (the safety timer above
  /// fires only on total silence, then resyncs). The resynced
  /// view is the arbiter: if the first send actually landed,
  /// the stage checks below already read as done (decided /
  /// exchanged), so nothing is re-sent. Same actionId reuse in
  /// _act dedupes the borderline case server-side.
  void _resendPendingTek() {
    final body = _pendingTek;
    final type = _pendingTekType;
    if (body == null || type == null || _pendingTekResent) return;
    final g = _game;
    var actionable = false;
    if (g != null && g.phase == Phase.play) {
      if (type == 'tek' || type == 'tek_pass') {
        actionable = g.tekStage == 'decide' && g.canTek;
      } else if (type == 'tek_give') {
        final p = g.pendingExchange;
        actionable = g.tekStage == 'exchange' &&
            p != null &&
            (p.from + 2) % 4 == _you;
      }
    }
    _pendingTekResent = true; // one resend per pending action
    if (!actionable) {
      _pendingTek = null;
      _pendingTekType = null;
      return;
    }
    unawaited(_act(body));
  }

  Future<void> _menu() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final leave = await showLeaveConfirm(context, online: true);
    if (!mounted) return;
    setState(() => _leaving = false);
    if (!leave) return;
    // Pop home NOW: awaiting the leave POST on a wedged network
    // held the exit hostage for the full HTTP timeout (device
    // report: exit took seconds while the table was frozen). The
    // server AI-takes-over the seat on its own disconnect timer;
    // this POST is a best-effort shortcut, never a gate.
    unawaited(() async {
      try {
        await widget.api.matchAction(widget.matchId, {'type': 'leave'});
      } catch (_) {}
    }());
    _goHome();
  }

  TableSeatInfo _parseSeat(Map<String, dynamic> j) {
    return TableSeatInfo(
      seat: (j['seat'] as num?)?.toInt() ?? 0,
      name: '${j['name'] ?? ''}',
      avatar: '${j['avatar'] ?? 'av_cyrus'}',
      frame: '${j['frame'] ?? 'fr_basic'}',
      level: (j['level'] as num?)?.toInt() ?? 1,
      publicId: (j['publicId'] as num?)?.toInt(),
      bot: j['bot'] == true,
      ai: j['ai'] == true,
      cardBack: '${j['cardBack'] ?? 'cb_classic'}',
    );
  }

  Card? _parseCard(dynamic v) {
    if (v is String) return Card.tryParse(v.toUpperCase());
    if (v is Map) {
      final s = '${v['s'] ?? ''}'.toUpperCase();
      final r = (v['r'] as num?)?.toInt();
      if (r == null) return null;
      return Card.tryParse('$s$r');
    }
    return null;
  }

  List<Card> _cards(dynamic v) => [
        for (final e in (v as List? ?? const []))
          if (_parseCard(e) != null) _parseCard(e)!,
      ];

  List<PlayedCard> _played(dynamic v) => [
        for (final e in (v as List? ?? const []))
          if (e is Map && _parseCard(e['card']) != null)
            PlayedCard(
              (e['seat'] as num?)?.toInt() ?? 0,
              _parseCard(e['card'])!,
            ),
      ];

  List<int> _ints(dynamic v) =>
      [for (final e in (v as List? ?? const [])) (e as num?)?.toInt() ?? 0];

  Phase _phase(String s) => switch (s) {
        'play' => Phase.play,
        'trickDone' => Phase.trickDone,
        'handDone' => Phase.handDone,
        'matchDone' => Phase.matchDone,
        _ => Phase.trump,
      };

  PlayerView _parseView(Map<String, dynamic> j) {
    Suit? trumpOf(dynamic t) {
      if (t == null) return null;
      final letter = '$t'.toUpperCase();
      for (final s in suits) {
        if (s.letter == letter) return s;
      }
      return null;
    }

    HandResult? hrOf(dynamic v) {
      if (v is! Map) return null;
      final m = Map<String, dynamic>.from(v);
      final tricks = _ints(m['tricks']);
      return HandResult(
        handNo: (m['handNo'] as num?)?.toInt() ?? 0,
        winnerTeam: (m['winnerTeam'] as num?)?.toInt() ?? 0,
        tricks: [tricks.isNotEmpty ? tricks[0] : 0, tricks.length > 1 ? tricks[1] : 0],
        hakemTeamWon: m['hakemTeamWon'] == true,
        points: (m['points'] as num?)?.toInt() ?? 1,
        kot: (m['kot'] as num?)?.toInt() ?? 0,
      );
    }

    PendingExchange? pendingOf(dynamic v) {
      if (v is! Map) return null;
      final m = Map<String, dynamic>.from(v);
      return PendingExchange((m['from'] as num?)?.toInt() ?? 0,
          card: _parseCard(m['card']));
    }

    TekExchange? lastOf(dynamic v) {
      if (v is! Map) return null;
      final m = Map<String, dynamic>.from(v);
      final from = (m['from'] as num?)?.toInt() ?? 0;
      return TekExchange(from, (m['to'] as num?)?.toInt() ?? partnerOf(from),
          trumpCard: _parseCard(m['trumpCard']),
          givenCard: _parseCard(m['givenCard']));
    }

    final tekList = j['tekUsed'] is List
        ? (j['tekUsed'] as List).map((e) => e == true).toList()
        : <bool>[];
    final tekUsed = [
      for (var i = 0; i < 4; i++) i < tekList.length && tekList[i]
    ];

    return PlayerView(
      seat: (j['seat'] as num?)?.toInt() ?? _you,
      handsLength: (j['handsLength'] as num?)?.toInt() ?? 3,
      target: (j['target'] as num?)?.toInt() ?? 2,
      phase: _phase('${j['phase'] ?? 'trump'}'),
      hakem: (j['hakem'] as num?)?.toInt() ?? 0,
      trump: trumpOf(j['trump']),
      hand: _cards(j['hand']),
      handCounts: _ints(j['handCounts']),
      legal: _cards(j['legal']),
      trick: _played(j['trick']),
      turn: (j['turn'] as num?)?.toInt() ?? -1,
      leader: (j['leader'] as num?)?.toInt() ?? 0,
      tricksWon: _ints(j['tricksWon']),
      handsWon: _ints(j['handsWon']),
      handNo: (j['handNo'] as num?)?.toInt() ?? 1,
      history: const [],
      lastTrick: null,
      trickWinner: (j['trickWinner'] as num?)?.toInt(),
      hakemReveal: j['hakemReveal'] == null ? null : _played(j['hakemReveal']),
      handResult: hrOf(j['handResult']),
      winnerTeam: (j['winnerTeam'] as num?)?.toInt(),
      seq: (j['seq'] as num?)?.toInt() ?? 0,
      redealDiscard:
          j['redealDiscard'] == null ? null : _played(j['redealDiscard']),
      tekUsed: tekUsed,
      pendingExchange: pendingOf(j['pendingExchange']),
      lastExchange: lastOf(j['lastExchange']),
      canRedeal: j['canRedeal'] == true,
      canTek: j['canTek'] == true,
      tekStage: j['tekStage'] as String?,
      tekDeclared: _ints(j['tekDeclared']),
      tekOutcome: j['tekOutcome'] as String?,
    );
  }

  /// Stale-connection + result-confirming pills. Rebuilt from
  /// the cheap 100ms notifier (tiny subtree) instead of forcing
  /// the whole screen/table to rebuild on every tick.
  Widget _pills(BuildContext ctx, int nowMs) {
    final game = _game;
    if (game == null) return const SizedBox.shrink();
    final confirming =
        game.phase == Phase.matchDone && _result == null && !_finishing;
    final confirmingStuck = confirming &&
        _confirmingSince != null &&
        nowMs - _confirmingSince! > 12000;
    final seqStagnant =
        (game.phase == Phase.play || game.phase == Phase.trump) &&
            _seqChangedMs > 0 &&
            nowMs - _seqChangedMs > 20000;
    // No successful poll/push for >6s (or a stagnant seq) while a
    // view is on screen: the table is stale — tell the player
    // instead of freezing silently. (Hanging polls never raise
    // _pollFails, so _lastOkMs liveness is the honest signal.)
    // While the server waits on ME (my card / my trump pick),
    // silence is expected — never banner "connecting" then.
    final stale = !_awaitingMe(game) &&
        ((_lastOkMs > 0 && nowMs - _lastOkMs > 6000) || seqStagnant);
    if (!stale && !confirming) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
                if (stale)
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 222,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xD91A0E07),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: GameColors.gold),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GameSpinner(
                                  size: (MediaQuery.sizeOf(ctx).width * 0.036)
                                      .clamp(11.0, 14.0)),
                              const SizedBox(width: 8),
                              Text(s('conn_lost'),
                                  style: TextStyle(
                                      fontSize: (MediaQuery.sizeOf(ctx).width * 0.031)
                                          .clamp(10.5, 12.0),
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (confirming)
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 96,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xB3000000),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: GameColors.line),
                        ),
                        child: confirmingStuck
                            ? ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 320),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(s('result_waiting'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontSize: (MediaQuery.sizeOf(ctx).width * 0.033)
                                                .clamp(11.0, 13.0),
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white)),
                                    const SizedBox(height: 10),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        GameButton.ghost(
                                          onPressed: () => unawaited(_load()),
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                          minHeight: (MediaQuery.sizeOf(ctx).width * 0.092)
                                              .clamp(30.0, 36.0),
                                          fontSize: (MediaQuery.sizeOf(ctx).width * 0.033)
                                              .clamp(11.0, 13.0),
                                          child: Text(s('retry')),
                                        ),
                                        const SizedBox(width: 8),
                                        GameButton.gold(
                                          onPressed: _goHome,
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                          minHeight: (MediaQuery.sizeOf(ctx).width * 0.092)
                                              .clamp(30.0, 36.0),
                                          fontSize: (MediaQuery.sizeOf(ctx).width * 0.033)
                                              .clamp(11.0, 13.0),
                                          child: Text(s('backHome')),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              )
                            : GameSpinner(
                                size: (MediaQuery.sizeOf(ctx).width * 0.051)
                                    .clamp(16.0, 20.0)),
                      ),
                    ),
                  ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    // Match finished but the table view is gone (rare resync race):
    // show the result popup full-bleed instead of the table.
    if (result != null && (_game == null || _seats.length != 4)) {
      return BodyGradient(
        child: Stack(
          children: [
            ResultPopup(
              result: result,
              offline: false,
              you: _you,
              api: widget.api,
              cfg: widget.cfg,
              onRewarded: widget.onRewarded,
              onBackHome: _goHome,
            ),
          ],
        ),
      );
    }
    final game = _game;
    if (game == null || _seats.length != 4) {
      return const BodyGradient(
        child: Center(child: GameSpinner()),
      );
    }
    final feltItem = shopItemById[widget.me?.tableSkin ?? 'tb_classic'];
    final felt = <(Color, Color)>[
      (
        feltItem == null ? const Color(0xFF1C7A52) : parseHex(feltItem.color1),
        feltItem == null ? const Color(0xFF0D4A30) : parseHex(feltItem.color2),
      )
    ];
    final startsIn = mathMax0(_turnStart - (_nowMs + _skew));

    return BodyGradient(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 512),
            child: Stack(
              children: [
                AbsorbPointer(
                  absorbing: result != null,
                  child: TableView(
                  you: _you,
                  game: game,
                  seats: _seats,
                  felt2: felt,
                  tableArt:
                      'assets/tables/online_${[3, 5, 7].contains(game.target * 2 - 1) ? game.target * 2 - 1 : 5}.webp',
                  myBack: widget.me?.cardBack.isNotEmpty == true
                      ? widget.me!.cardBack
                      : 'cb_classic',
                  matchKey: '${widget.matchId}',
                  startsInMs: startsIn,
                  deadlineMs: _deadline,
                  tekDeadlineMs: _tekDeadline,
                  skewMs: _skew,
                  chat: _chat,
                  canResume: _canResume,
                  showChat: true,
                  onPlay: (c) => _act({'type': 'play', 'card': (c as dynamic).id}),
                  onTrump: (s) => _act({'type': 'trump', 'suit': s.letter}),
                  onRedeal: () => _act({'type': 'redeal'}),
                  onTek: () => _act({'type': 'tek'}),
                  onTekPass: () => _act({'type': 'tek_pass'}),
                  onExchangeGive: (c) =>
                      _act({'type': 'tek_give', 'card': (c as dynamic).id}),
                  onProfile: (seat) {
                    final pid = _seats[seat].publicId;
                    if (pid != null) widget.onProfile?.call(pid);
                  },
                  onMenu: _menu,
                  onChat: (code) => _sendChat(code),
                  onResume: () => _act({'type': 'resume'}),
                  nowListenable: _nowN,
                ),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: _nowN,
                  builder: (ctx, nowMs, _) => _pills(ctx, nowMs),
                ),
                if (result != null)
                  Positioned.fill(
                    child: ResultPopup(
                      result: result,
                      offline: false,
                      you: _you,
                      api: widget.api,
                      cfg: widget.cfg,
                      onRewarded: widget.onRewarded,
                      onBackHome: _goHome,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

int mathMax0(int v) => v < 0 ? 0 : v;
