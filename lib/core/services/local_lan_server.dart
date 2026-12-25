import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/features/players/data/players_repository.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/data/sessions_repository.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

class LanServerState {
  const LanServerState({
    this.isRunning = false,
    this.url,
    this.port,
    this.candidateUrls = const [],
    this.selfCheckPassed = false,
    this.error,
  });

  final bool isRunning;
  final String? url;
  final int? port;
  final List<String> candidateUrls;
  final bool selfCheckPassed;
  final String? error;

  String? get joinUrl => url == null ? null : '$url/join';
  String? get boardUrl => url == null ? null : '$url/board';
}

final localLanServerProvider =
    NotifierProvider<LocalLanServerController, LanServerState>(
  LocalLanServerController.new,
);

class LocalLanServerController extends Notifier<LanServerState> {
  LocalLanServer? _server;

  @override
  LanServerState build() {
    ref.onDispose(() {
      _server?.stop();
    });
    return const LanServerState();
  }

  Future<void> start({VoidCallback? onMutated}) async {
    if (kIsWeb) {
      state = const LanServerState(
        error: 'Local Wi-Fi server is only available on mobile/desktop hosts.',
      );
      return;
    }
    try {
      await _server?.stop();
      final sessionsRepo = ref.read(sessionsRepositoryProvider);
      final playersRepo = ref.read(playersRepositoryProvider);

      _server = LocalLanServer(
        fetchSessionData: () => sessionsRepo.fetchActiveSessionData(),
        fetchRoster: () => playersRepo.fetchPlayers(includeArchived: false),
        onCheckIn: ({
          required String sessionId,
          String? playerId,
          String? fullName,
          PlayerGender gender = PlayerGender.male,
        }) async {
          var pid = playerId;
          if (pid == null || pid.isEmpty) {
            final created = await playersRepo.createPlayer(
              fullName: fullName!,
              gender: gender,
            );
            pid = created.id;
          }
          await sessionsRepo.addSessionPlayer(sessionId, pid);
          return pid;
        },
        onUpdateStatus: ({
          required String sessionId,
          required String playerId,
          required SessionAttendanceStatus status,
        }) async {
          await sessionsRepo.updatePlayerAvailability(
            sessionId,
            playerId,
            status,
          );
        },
        onMutated: onMutated,
      );
      final url = await _server!.start();
      final healthy = await _server!.verifySelfHealth();
      state = LanServerState(
        isRunning: true,
        url: url,
        port: _server!.port,
        candidateUrls: _server!.candidateUrls,
        selfCheckPassed: healthy,
      );
    } catch (e) {
      state = LanServerState(isRunning: false, error: e.toString());
    }
  }

  void selectUrl(String url) {
    if (!state.isRunning) return;
    state = LanServerState(
      isRunning: true,
      url: url,
      port: state.port,
      candidateUrls: state.candidateUrls,
      selfCheckPassed: state.selfCheckPassed,
    );
  }

  void setCustomIp(String ip) {
    final trimmed = ip.trim();
    if (!state.isRunning || trimmed.isEmpty || state.port == null) return;
    final clean = trimmed.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final customUrl = clean.contains(':') ? 'http://$clean' : 'http://$clean:${state.port}';
    final updatedCandidates = {customUrl, ...state.candidateUrls}.toList();
    state = LanServerState(
      isRunning: true,
      url: customUrl,
      port: state.port,
      candidateUrls: updatedCandidates,
      selfCheckPassed: state.selfCheckPassed,
    );
  }

  Future<void> stop() async {
    await _server?.stop();
    _server = null;
    state = const LanServerState(isRunning: false);
  }

  void notifyClients() {
    _server?.broadcastRefresh();
  }
}

/// Embedded zero-internet HTTP + SSE server allowing players on the same
/// Wi-Fi / hotspot to scan a QR code, check in, and watch live courts/queues
/// directly in their phone browser without installing any app.
class LocalLanServer {
  LocalLanServer({
    LocalDatabaseService? localDb,
    Future<SessionStateData> Function()? fetchSessionData,
    Future<List<Player>> Function()? fetchRoster,
    Future<String> Function({
      required String sessionId,
      String? playerId,
      String? fullName,
      PlayerGender gender,
    })? onCheckIn,
    Future<void> Function({
      required String sessionId,
      required String playerId,
      required SessionAttendanceStatus status,
    })? onUpdateStatus,
    this.onMutated,
  })  : _fetchSessionData = fetchSessionData ??
            (() => localDb!.fetchActiveSessionData()),
        _fetchRoster =
            fetchRoster ?? (() => localDb!.fetchPlayers(includeArchived: false)),
        _onCheckIn = onCheckIn ??
            (({
              required String sessionId,
              String? playerId,
              String? fullName,
              PlayerGender gender = PlayerGender.male,
            }) async {
              var pid = playerId;
              if (pid == null || pid.isEmpty) {
                final created = await localDb!.createPlayer(
                  fullName: fullName!,
                  gender: gender,
                );
                pid = created.id;
              }
              await localDb!.addSessionPlayer(sessionId, pid, isGuest: true);
              return pid;
            }),
        _onUpdateStatus = onUpdateStatus ??
            (({
              required String sessionId,
              required String playerId,
              required SessionAttendanceStatus status,
            }) async {
              await localDb!.updatePlayerAvailability(
                sessionId,
                playerId,
                status,
              );
            });

  final Future<SessionStateData> Function() _fetchSessionData;
  final Future<List<Player>> Function() _fetchRoster;
  final Future<String> Function({
    required String sessionId,
    String? playerId,
    String? fullName,
    PlayerGender gender,
  }) _onCheckIn;
  final Future<void> Function({
    required String sessionId,
    required String playerId,
    required SessionAttendanceStatus status,
  }) _onUpdateStatus;
  final VoidCallback? onMutated;

  HttpServer? _httpServer;
  final List<HttpResponse> _sseClients = [];
  String? _baseUrl;
  List<String> _candidateUrls = const [];

  bool get isRunning => _httpServer != null;
  int? get port => _httpServer?.port;
  String? get baseUrl => _baseUrl;
  List<String> get candidateUrls => _candidateUrls;

  Future<String> start({int? port}) async {
    final portsToTry = port != null ? [port] : [8080, 8081, 8082, 0];
    Object? lastError;
    for (final p in portsToTry) {
      try {
        _httpServer = await HttpServer.bind(
          InternetAddress.anyIPv4,
          p,
          shared: true,
        );
        break;
      } catch (e) {
        lastError = e;
      }
    }
    if (_httpServer == null) {
      throw StateError('Could not start local Wi-Fi server: $lastError');
    }

    final actualPort = _httpServer!.port;
    final ips = await detectRankedLanIps();
    _candidateUrls = ips.map((ip) => 'http://$ip:$actualPort').toList();
    _baseUrl = _candidateUrls.isNotEmpty
        ? _candidateUrls.first
        : 'http://127.0.0.1:$actualPort';
    _httpServer!.listen(_handleRequest);
    return _baseUrl!;
  }

  Future<void> stop() async {
    for (final res in List<HttpResponse>.from(_sseClients)) {
      try {
        await res.close();
      } catch (_) {}
    }
    _sseClients.clear();
    await _httpServer?.close(force: true);
    _httpServer = null;
    _baseUrl = null;
    _candidateUrls = const [];
  }

  void broadcastRefresh() {
    final dead = <HttpResponse>[];
    for (final res in _sseClients) {
      try {
        res.write('data: refresh\n\n');
      } catch (_) {
        dead.add(res);
      }
    }
    for (final d in dead) {
      _sseClients.remove(d);
    }
  }

  /// Self-tests the running local HTTP server via loopback `/api/ping`.
  Future<bool> verifySelfHealth() async {
    final p = _httpServer?.port;
    if (p == null) return false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.get('127.0.0.1', p, '/api/ping');
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Ranks local IPv4 addresses using Android's official ConnectivityManager
  /// (SELinux-safe on Android 11–16) first, then Dart NetworkInterface fallback.
  static Future<List<String>> detectRankedLanIps() async {
    final unique = <String>[];

    // 1. Official Android ConnectivityManager + Hotspot interface lookup
    if (!kIsWeb && Platform.isAndroid) {
      try {
        const channel = MethodChannel('sheeshaball/network');
        final nativeIps =
            await channel.invokeListMethod<String>('getLanIps') ?? const [];
        for (final ip in nativeIps) {
          if (ip.isNotEmpty && !unique.contains(ip)) {
            unique.add(ip);
          }
        }
      } catch (_) {}
    }

    // 2. Dart NetworkInterface fallback (iOS / desktop / older Android)
    final scored = <({String ip, int score})>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        // Skip obvious cellular, VPN, or virtual tunnel interfaces
        final isCellularOrVpn = name.contains('rmnet') ||
            name.contains('ccmni') ||
            name.contains('pdp') ||
            name.contains('tun') ||
            name.contains('ppp') ||
            name.contains('dummy') ||
            name.contains('docker') ||
            name.contains('vethernet');

        final isWifiOrHotspot = name.contains('wlan') ||
            name.contains('swlan') ||
            name.contains('ap') ||
            name.contains('softap') ||
            name.contains('wi-fi') ||
            name.contains('wifi') ||
            name.contains('en0') ||
            name.contains('wireless');

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;

          var score = 0;
          if (isWifiOrHotspot) score += 100;
          if (isCellularOrVpn) score -= 200;
          if (ip.startsWith('192.168.')) {
            score += 50;
          } else if (ip.startsWith('172.')) {
            score += 30;
          } else if (ip.startsWith('10.')) {
            score += 10;
          } else {
            score -= 50; // Likely public carrier IP
          }
          scored.add((ip: ip, score: score));
        }
      }
    } catch (_) {}

    scored.sort((a, b) => b.score.compareTo(a.score));
    for (final entry in scored) {
      if (entry.score < -50) continue; // Filter out cellular/VPN
      if (!unique.contains(entry.ip)) unique.add(entry.ip);
    }
    return unique;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final path = req.uri.path;
    final res = req.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type');

    if (req.method == 'OPTIONS') {
      res.statusCode = HttpStatus.noContent;
      await res.close();
      return;
    }

    try {
      if (path == '/api/ping') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true}));
        await res.close();
        return;
      }

      if (path == '/events') {
        res.headers.contentType =
            ContentType('text', 'event-stream', charset: 'utf-8');
        res.headers.set('Cache-Control', 'no-cache');
        res.headers.set('Connection', 'keep-alive');
        res.bufferOutput = false;
        res.write('data: connected\n\n');
        _sseClients.add(res);
        res.done.whenComplete(() => _sseClients.remove(res));
        return;
      }

      if (path == '/api/state' && req.method == 'GET') {
        final payload = await _buildStateJson();
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(payload));
        await res.close();
        return;
      }

      if (path == '/api/checkin' && req.method == 'POST') {
        final body = await utf8.decoder.bind(req).join();
        final map = jsonDecode(body) as Map<String, dynamic>;
        final data = await _fetchSessionData();
        final session = data.session;
        if (session == null) {
          res.statusCode = HttpStatus.notFound;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'error': 'No active session.'}));
          await res.close();
          return;
        }
        final existingPid = map['playerId'] as String?;
        final fullName = (map['fullName'] as String? ?? '').trim();
        if ((existingPid == null || existingPid.isEmpty) && fullName.isEmpty) {
          res.statusCode = HttpStatus.badRequest;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'error': 'Name or playerId is required.'}));
          await res.close();
          return;
        }
        final pid = await _onCheckIn(
          sessionId: session.id,
          playerId: existingPid,
          fullName: fullName,
          gender: PlayerGender.fromDb(map['gender'] as String?),
        );
        broadcastRefresh();
        onMutated?.call();
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true, 'playerId': pid}));
        await res.close();
        return;
      }

      if (path == '/api/status' && req.method == 'POST') {
        final body = await utf8.decoder.bind(req).join();
        final map = jsonDecode(body) as Map<String, dynamic>;
        final data = await _fetchSessionData();
        final session = data.session;
        final playerId = map['playerId'] as String?;
        final next = SessionAttendanceStatus.fromDb(
          (map['status'] as String?) ?? 'available',
        );
        if (session != null && playerId != null && playerId.isNotEmpty) {
          await _onUpdateStatus(
            sessionId: session.id,
            playerId: playerId,
            status: next,
          );
          broadcastRefresh();
          onMutated?.call();
        }
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true}));
        await res.close();
        return;
      }

      if (path == '/board') {
        res.headers.contentType = ContentType.html;
        res.write(_boardHtml);
        await res.close();
        return;
      }

      // Default / or /join -> Player Companion Web View
      res.headers.contentType = ContentType.html;
      res.write(_joinHtml);
      await res.close();
    } catch (e) {
      res.statusCode = HttpStatus.internalServerError;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'error': e.toString()}));
      await res.close();
    }
  }

  Future<Map<String, dynamic>> _buildStateJson() async {
    final data = await _fetchSessionData();
    final allPlayers = await _fetchRoster();
    final session = data.session;
    if (session == null) {
      return {'active': false};
    }

    final matchById = {for (final m in data.matches) m.id: m};
    final pods = const MatchmakingEngine().previewUpNextPods(
      session: session,
      sessionPlayers: data.sessionPlayers,
      sessionMatches: data.matches,
      podCount: 3,
    );

    final courts = data.courts.map((c) {
      final m = c.currentMatchId != null ? matchById[c.currentMatchId] : null;
      return {
        'id': c.id,
        'name': c.name,
        'tier': c.tier.label,
        'status': c.status.dbValue,
        'teamA': m?.teamALabel,
        'teamB': m?.teamBLabel,
        'teamAIds': m?.teamAPlayers.map((p) => p.id).toList() ?? [],
        'teamBIds': m?.teamBPlayers.map((p) => p.id).toList() ?? [],
      };
    }).toList();

    final waiting = data.eligiblePlayers
        .map((sp) => {
              'playerId': sp.playerId,
              'name': sp.player.shortName,
              'gamesPlayed': sp.gamesPlayed,
              'status': sp.status.dbValue,
            })
        .toList();

    final inSessionIds = data.sessionPlayers
        .where((sp) => sp.status != SessionAttendanceStatus.leftSession)
        .map((sp) => sp.playerId)
        .toSet();

    return {
      'active': true,
      'session': {
        'id': session.id,
        'name': session.name,
        'format': session.format,
        'mode': session.matchmakingMode.label,
        'joinCode': session.joinCode,
      },
      'courts': courts,
      'onDeckPods': pods
          .map((pod) => pod.map((p) => p.player.shortName).toList())
          .toList(),
      'waiting': waiting,
      'roster': allPlayers
          .where((p) => !inSessionIds.contains(p.id))
          .map((p) => {'id': p.id, 'name': p.displayName})
          .toList(),
    };
  }
}

const String _joinHtml = r'''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Sheeshaball Live Queue</title>
  <style>
    body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:#0a1420;color:#f1f5f9;padding:16px}
    .card{background:#122031;border:1px solid #233952;border-radius:14px;padding:14px;margin-bottom:12px}
    h1{margin:0 0 4px;font-size:20px;color:#e5be50}
    h2{margin:0 0 8px;font-size:13px;text-transform:uppercase;letter-spacing:1px;color:#94a3b8}
    .pill{display:inline-block;padding:5px 10px;border-radius:999px;background:#1a2d44;font-size:12px;margin:3px;border:1px solid #233952;color:#f1f5f9}
    .pill-btn{cursor:pointer}
    .live{border-color:#0d9488;border-width:2px}
    .btn{background:#e5be50;color:#102a43;border:none;border-radius:10px;padding:11px 14px;font-weight:800;cursor:pointer;width:100%;font-size:14px}
    .btn-out{background:transparent;color:#f1f5f9;border:1px solid #233952;border-radius:10px;padding:8px 12px;cursor:pointer;font-weight:700}
    input,select{background:#1a2d44;color:#fff;border:1px solid #233952;border-radius:10px;padding:10px;width:100%;box-sizing:border-box;margin-bottom:8px;font-size:14px}
    .alert{background:#16834b;color:#fff;padding:14px;border-radius:12px;font-weight:800;margin-bottom:12px;text-align:center}
  </style>
</head>
<body>
  <div id="app">Loading Sheeshaball live queue...</div>
  <script>
    let myId = localStorage.getItem('sheeshaball_pid') || '';
    function esc(s){return String(s||'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));}
    async function load() {
      try {
        const r = await fetch('/api/state', {cache:'no-store'});
        const d = await r.json();
        const el = document.getElementById('app');
        if (!d.active) { el.innerHTML = '<div class="card"><h1>No Active Session</h1></div>'; return; }
        let onCourt = null;
        for (const c of d.courts) {
          if ((c.teamAIds||[]).includes(myId) || (c.teamBIds||[]).includes(myId)) onCourt = c;
        }
        const qIdx = d.waiting.findIndex(w => w.playerId === myId);
        let html = '<h1>' + esc(d.session.name) + '</h1><div style="color:#94a3b8;margin-bottom:12px">' + esc(d.session.mode) + '</div>';
        if (onCourt) {
          html += '<div class="alert">YOU ARE UP ON ' + esc(onCourt.name).toUpperCase() + '!<br/>' + esc(onCourt.teamA) + ' vs ' + esc(onCourt.teamB) + '</div>';
        } else if (qIdx >= 0) {
          html += '<div class="card"><strong>Your Queue Position: #' + (qIdx + 1) + '</strong><div style="margin-top:8px"><button class="btn-out" onclick="setStatus(\'resting\')">Take a Break</button></div></div>';
        }
        html += '<div class="card"><h2>Self Check-In</h2>';
        if (d.roster && d.roster.length) {
          html += '<div style="margin-bottom:10px"><div style="font-size:12px;color:#94a3b8;margin-bottom:4px">Tap your name from club roster:</div>' +
            d.roster.slice(0, 24).map(p => '<button class="pill pill-btn" onclick="checkinExisting(\'' + esc(p.id) + '\')">' + esc(p.name) + '</button>').join('') +
            '</div>';
        }
        html += '<input id="gname" placeholder="Or enter guest name..." /><select id="ggender"><option value="M">Male</option><option value="F">Female</option></select><button class="btn" onclick="checkin()">Join Queue</button></div>';
        html += '<div class="card"><h2>Live Courts</h2>' + d.courts.map(c => '<div class="card ' + (c.status==='in_progress'?'live':'') + '"><strong>' + esc(c.name) + '</strong> <span class="pill">' + esc(c.tier) + '</span><div style="margin-top:6px">' + (c.teamA ? (esc(c.teamA) + ' vs ' + esc(c.teamB)) : 'Open Court') + '</div></div>').join('') + '</div>';
        if (d.onDeckPods && d.onDeckPods.length) {
          html += '<div class="card"><h2>On Deck</h2>' + d.onDeckPods.map((p,i) => '<div style="margin-bottom:6px"><strong>Pod ' + (i+1) + ':</strong> ' + p.map(esc).join(' • ') + '</div>').join('') + '</div>';
        }
        html += '<div class="card"><h2>Waiting (' + d.waiting.length + ')</h2>' + d.waiting.map((w,i) => '<span class="pill">' + (i+1) + '. ' + esc(w.name) + ' (' + w.gamesPlayed + 'GP)</span>').join('') + '</div>';
        el.innerHTML = html;
      } catch (err) {
        console.error(err);
      }
    }
    async function checkinExisting(playerId) {
      const r = await fetch('/api/checkin', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({playerId})});
      const j = await r.json();
      if (j.playerId) { myId = j.playerId; localStorage.setItem('sheeshaball_pid', myId); }
      load();
    }
    async function checkin() {
      const fullName = document.getElementById('gname').value.trim();
      const gender = document.getElementById('ggender').value;
      if (!fullName) return;
      const r = await fetch('/api/checkin', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({fullName,gender})});
      const j = await r.json();
      if (j.playerId) { myId = j.playerId; localStorage.setItem('sheeshaball_pid', myId); }
      load();
    }
    async function setStatus(status) {
      if (!myId) return;
      await fetch('/api/status', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({playerId:myId,status})});
      load();
    }
    load();
    setInterval(load, 4000);
    try {
      const es = new EventSource('/events');
      es.onmessage = () => load();
    } catch (_) {}
  </script>
</body>
</html>
''';

const String _boardHtml = r'''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Sheeshaball TV Court Board</title>
  <style>
    body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:#0a1420;color:#f1f5f9;padding:20px}
    .grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:14px;margin-top:14px}
    .card{background:#122031;border:2px solid #233952;border-radius:16px;padding:18px}
    .live{border-color:#0d9488}
    h1{margin:0;color:#e5be50;font-size:26px}
    .vs{color:#e5be50;font-weight:800;font-size:13px;margin:4px 0}
    .team{font-size:22px;font-weight:800}
    .pod{background:#1a2d44;border:1px solid #0d9488;border-radius:12px;padding:12px;margin-top:10px;font-size:18px;font-weight:700}
  </style>
</head>
<body>
  <div id="board">Loading TV Court Board...</div>
  <script>
    function esc(s){return String(s||'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));}
    async function load() {
      try {
        const r = await fetch('/api/state', {cache:'no-store'});
        const d = await r.json();
        const el = document.getElementById('board');
        if (!d.active) { el.innerHTML = '<h1>No Active Session</h1>'; return; }
        let html = '<h1>' + esc(d.session.name) + ' • LIVE COURT BOARD</h1>';
        html += '<div class="grid">' + d.courts.map(c => '<div class="card ' + (c.status==='in_progress'?'live':'') + '"><div style="font-weight:800;color:#94a3b8">' + esc(c.name).toUpperCase() + ' • ' + esc(c.tier).toUpperCase() + '</div><div style="margin-top:10px">' + (c.teamA ? ('<div class="team">' + esc(c.teamA) + '</div><div class="vs">VS</div><div class="team">' + esc(c.teamB) + '</div>') : '<div style="color:#64748b;font-size:18px">OPEN COURT</div>') + '</div></div>').join('') + '</div>';
        if (d.onDeckPods && d.onDeckPods.length) {
          html += '<h2 style="margin-top:24px;color:#0d9488">ON DECK</h2>' + d.onDeckPods.map((p,i) => '<div class="pod">POD ' + (i+1) + ': ' + p.map(esc).join('  •  ') + '</div>').join('');
        }
        el.innerHTML = html;
      } catch (err) {
        console.error(err);
      }
    }
    load();
    setInterval(load, 4000);
    try {
      const es = new EventSource('/events');
      es.onmessage = () => load();
    } catch (_) {}
  </script>
</body>
</html>
''';
