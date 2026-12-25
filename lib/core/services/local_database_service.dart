import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/elo_calculator.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/algorithms/tournament_generator.dart';
import 'package:sheeshaball/core/config/app_config.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/rankings/domain/leaderboard_entry.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/tournaments/domain/tournament_models.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

const _localModePrefKey = 'sheeshaball_local_mode_enabled';
const _legacyLocalModePrefKey = 'mfgc_local_mode_enabled';

final localModeProvider =
    AsyncNotifierProvider<LocalModeNotifier, bool>(LocalModeNotifier.new);

class LocalModeNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_localModePrefKey)) {
      return prefs.getBool(_localModePrefKey) ?? true;
    }
    if (prefs.containsKey(_legacyLocalModePrefKey)) {
      final legacy = prefs.getBool(_legacyLocalModePrefKey) ?? true;
      await prefs.setBool(_localModePrefKey, legacy);
      return legacy;
    }
    // Default to local-first mode so anyone can run queues & brackets immediately.
    return !AppConfig.isConfigured || true;
  }

  Future<void> setLocalMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_localModePrefKey, enabled);
    state = AsyncData(enabled);
  }
}

final localDatabaseProvider = Provider<LocalDatabaseService>((ref) {
  return LocalDatabaseService();
});

/// Full offline JSON-backed persistence engine stored in the app's documents
/// directory (`sheeshaball_local_db.json`).
class LocalDatabaseService {
  LocalDatabaseService({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryProvider;
  final _uuid = const Uuid();
  Map<String, dynamic>? _cache;
  bool _ratingsDirty = true;
  Future<void> _writeQueue = Future.value();

  Future<File> _dbFile() async {
    final dir = await _directoryProvider();
    final newFile = File('${dir.path}/sheeshaball_local_db.json');
    if (!await newFile.exists()) {
      final legacyFile = File('${dir.path}/mfgc_local_db.json');
      if (await legacyFile.exists()) {
        await legacyFile.copy(newFile.path);
      }
    }
    return newFile;
  }

  Future<Map<String, dynamic>> _load() async {
    if (_cache != null) return _cache!;
    final file = await _dbFile();
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _cache = {
          'players': List<Map<String, dynamic>>.from(
              (decoded['players'] as List?) ?? []),
          'sessions': List<Map<String, dynamic>>.from(
              (decoded['sessions'] as List?) ?? []),
          'session_players': List<Map<String, dynamic>>.from(
              (decoded['session_players'] as List?) ?? []),
          'courts': List<Map<String, dynamic>>.from(
              (decoded['courts'] as List?) ?? []),
          'matches': List<Map<String, dynamic>>.from(
              (decoded['matches'] as List?) ?? []),
          'tournaments': List<Map<String, dynamic>>.from(
              (decoded['tournaments'] as List?) ?? []),
        };
        return _cache!;
      } catch (_) {}
    }
    _cache = {
      'players': <Map<String, dynamic>>[],
      'sessions': <Map<String, dynamic>>[],
      'session_players': <Map<String, dynamic>>[],
      'courts': <Map<String, dynamic>>[],
      'matches': <Map<String, dynamic>>[],
      'tournaments': <Map<String, dynamic>>[],
    };
    return _cache!;
  }

  Future<void> _save() {
    if (_cache == null) return Future.value();
    final snapshot = jsonEncode(_cache);
    _writeQueue = _writeQueue.then((_) async {
      final file = await _dbFile();
      final tmpFile = File('${file.path}.tmp');
      await tmpFile.writeAsString(snapshot, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmpFile.rename(file.path);
    });
    return _writeQueue;
  }

  List<Map<String, dynamic>> _list(Map<String, dynamic> db, String key) =>
      db[key] as List<Map<String, dynamic>>;

  void _recalculateLocalRatings(Map<String, dynamic> db, {bool force = false}) {
    if (!force && !_ratingsDirty) return;
    _ratingsDirty = false;
    const calc = EloCalculator();
    final players = _list(db, 'players');
    final playerIds = players.map((p) => p['id'] as String).toList();
    final eloMatches = <EloMatchRecord>[];

    for (final m in _list(db, 'matches')) {
      final parts = (m['participants'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final teamA = parts
          .where((p) => p['side'] == 'A')
          .map((p) => p['player_id'] as String)
          .toList();
      final teamB = parts
          .where((p) => p['side'] == 'B')
          .map((p) => p['player_id'] as String)
          .toList();
      final completedAt = m['completed_at'] != null
          ? (DateTime.tryParse(m['completed_at'] as String) ?? DateTime.utc(1970))
          : DateTime.utc(1970);

      eloMatches.add(EloMatchRecord(
        matchId: m['id'] as String,
        format: (m['format'] as String?) ?? 'doubles',
        isRanked: (m['is_ranked'] as bool?) ?? false,
        status: (m['status'] as String?) ?? 'pending',
        winnerSide: m['winner_side'] as String?,
        teamAPlayerIds: teamA,
        teamBPlayerIds: teamB,
        completedAt: completedAt,
      ));
    }

    final singles = calc.recalculateAll(
      playerIds: playerIds,
      matches: eloMatches,
      format: 'singles',
    );
    final doubles = calc.recalculateAll(
      playerIds: playerIds,
      matches: eloMatches,
      format: 'doubles',
    );

    for (final p in players) {
      final pid = p['id'] as String;
      final s = singles.playerStates[pid]!;
      final d = doubles.playerStates[pid]!;
      p['player_ratings'] = [
        {
          'format': 'singles',
          'rating': s.rating,
          'highest_rating': s.highestRating,
          'ranked_matches_played': s.rankedMatchesPlayed,
        },
        {
          'format': 'doubles',
          'rating': d.rating,
          'highest_rating': d.highestRating,
          'ranked_matches_played': d.rankedMatchesPlayed,
        },
      ];
    }
  }

  /// Exports the entire local database as formatted JSON for backup
  /// using a background isolate to avoid blocking the UI thread.
  Future<String> exportFullDatabaseJson() async {
    final db = await _load();
    final rawCompact = jsonEncode(db);
    return Isolate.run(() {
      final parsed = jsonDecode(rawCompact);
      return const JsonEncoder.withIndent('  ').convert(parsed);
    });
  }

  /// Validates and restores the entire local database from a backup JSON string
  /// using a background isolate for decoding large backups.
  Future<void> restoreFromDatabaseJson(String rawJson) async {
    final dynamic decoded;
    try {
      decoded = await Isolate.run(() => jsonDecode(rawJson));
    } catch (_) {
      throw const ValidationException('Invalid JSON backup file.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ValidationException('Backup JSON must be an object.');
    }
    const requiredKeys = [
      'players',
      'sessions',
      'session_players',
      'courts',
      'matches',
      'tournaments',
    ];
    for (final k in requiredKeys) {
      if (decoded[k] != null && decoded[k] is! List) {
        throw ValidationException('Backup key "$k" must be a list.');
      }
    }
    _cache = {
      for (final k in requiredKeys)
        k: List<Map<String, dynamic>>.from(
          ((decoded[k] as List?) ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map)),
        ),
    };
    _recalculateLocalRatings(_cache!, force: true);
    await _save();
  }

  /// Captures an in-memory JSON snapshot for instant undo rollback.
  Future<String> captureLocalSnapshot() async {
    final db = await _load();
    return jsonEncode(db);
  }

  /// Restores an in-memory JSON snapshot for instant undo rollback.
  Future<void> restoreLocalSnapshot(String rawJson) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    const requiredKeys = [
      'players',
      'sessions',
      'session_players',
      'courts',
      'matches',
      'tournaments',
    ];
    _cache = {
      for (final k in requiredKeys)
        k: List<Map<String, dynamic>>.from(
          ((decoded[k] as List?) ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map)),
        ),
    };
    _ratingsDirty = true;
    _recalculateLocalRatings(_cache!, force: true);
    await _save();
  }

  /// Swaps two waiting players' queue timestamps to bump order without resting.
  Future<void> swapQueueOrder({
    required String sessionId,
    required String playerIdA,
    required String playerIdB,
  }) async {
    final db = await _load();
    final list = _list(db, 'session_players');
    final a = list
        .where((e) => e['session_id'] == sessionId && e['player_id'] == playerIdA)
        .firstOrNull;
    final b = list
        .where((e) => e['session_id'] == sessionId && e['player_id'] == playerIdB)
        .firstOrNull;
    if (a == null || b == null) return;
    final tmp = a['waiting_since'];
    a['waiting_since'] = b['waiting_since'];
    b['waiting_since'] = tmp;
    await _save();
  }

  // ---------------------------------------------------------------------------
  // Players
  // ---------------------------------------------------------------------------
  Future<List<Player>> fetchPlayers({bool includeArchived = true}) async {
    final db = await _load();
    final players = _list(db, 'players');
    final matches = _list(db, 'matches');

    final statsByPlayer =
        <String, List<({bool won, DateTime? completedAt})>>{};

    for (final m in matches) {
      final status = m['status'] as String;
      final walkoverCounts = (m['walkover_counts_for_stats'] as bool?) ?? false;
      final counts = status == 'completed' ||
          ((status == 'walkover' || status == 'forfeit') && walkoverCounts);
      if (!counts) continue;
      final winnerSide = m['winner_side'] as String?;
      if (winnerSide == null) continue;
      final completedAt = m['completed_at'] != null
          ? DateTime.tryParse(m['completed_at'] as String)
          : null;

      final parts = (m['participants'] as List<dynamic>? ?? []);
      for (final p in parts) {
        final pm = p as Map<String, dynamic>;
        final pid = pm['player_id'] as String;
        final side = pm['side'] as String;
        statsByPlayer.putIfAbsent(pid, () => []).add((
          won: side == winnerSide,
          completedAt: completedAt,
        ));
      }
    }

    final result = <Player>[];
    for (final row in players) {
      if (!includeArchived && (row['is_archived'] as bool? ?? false)) continue;
      final pid = row['id'] as String;
      final hist = statsByPlayer[pid] ?? [];
      hist.sort((a, b) => (b.completedAt ?? DateTime(1970))
          .compareTo(a.completedAt ?? DateTime(1970)));
      final wins = hist.where((e) => e.won).length;
      final losses = hist.length - wins;
      var streak = 0;
      for (final h in hist) {
        if (h.won) {
          streak++;
        } else {
          break;
        }
      }
      result.add(Player.fromJson(
        row,
        totalMatches: hist.length,
        wins: wins,
        losses: losses,
        currentStreak: streak,
      ));
    }

    result.sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    return result;
  }

  Future<List<Player>> findPotentialDuplicates(
    String fullName, {
    String? excludePlayerId,
  }) async {
    final norm = fullName.trim().toLowerCase();
    if (norm.isEmpty) return [];
    final all = await fetchPlayers();
    return all
        .where((p) =>
            p.id != excludePlayerId && p.fullName.trim().toLowerCase() == norm)
        .toList();
  }

  Future<Player> createPlayer({
    required String fullName,
    String? nickname,
    PlayerGender gender = PlayerGender.male,
    SkillLevel skillLevel = SkillLevel.intermediate,
    double? skillRating,
    String? duprId,
  }) async {
    final db = await _load();
    final now = DateTime.now().toUtc().toIso8601String();
    final id = _uuid.v4();
    final row = {
      'id': id,
      'full_name': fullName.trim(),
      'nickname': (nickname != null && nickname.trim().isNotEmpty)
          ? nickname.trim()
          : null,
      'gender': gender.dbValue,
      'initial_skill_level': skillLevel.label,
      'skill_rating': skillRating,
      'dupr_id': (duprId != null && duprId.trim().isNotEmpty)
          ? duprId.trim()
          : null,
      'is_archived': false,
      'registered_at': now,
      'created_at': now,
    };
    _list(db, 'players').add(row);
    await _save();
    return Player.fromJson(row);
  }

  Future<int> createPlayersBatch(
    List<({String fullName, String? nickname, PlayerGender gender})> entries,
  ) async {
    final db = await _load();
    final now = DateTime.now().toUtc().toIso8601String();
    var count = 0;
    for (final e in entries) {
      if (e.fullName.trim().isEmpty) continue;
      _list(db, 'players').add({
        'id': _uuid.v4(),
        'full_name': e.fullName.trim(),
        'nickname': (e.nickname != null && e.nickname!.trim().isNotEmpty)
            ? e.nickname!.trim()
            : null,
        'gender': e.gender.dbValue,
        'initial_skill_level': 'Intermediate',
        'is_archived': false,
        'registered_at': now,
        'created_at': now,
      });
      count++;
    }
    await _save();
    return count;
  }

  Future<void> updatePlayer({
    required String playerId,
    required String fullName,
    String? nickname,
    required PlayerGender gender,
    SkillLevel? skillLevel,
    double? skillRating,
    bool updateSkillRating = false,
    String? duprId,
    bool updateDuprId = false,
  }) async {
    final db = await _load();
    final row = _list(db, 'players').firstWhere((p) => p['id'] == playerId);
    row['full_name'] = fullName.trim();
    row['nickname'] =
        (nickname != null && nickname.trim().isNotEmpty) ? nickname.trim() : null;
    row['gender'] = gender.dbValue;
    if (skillLevel != null) {
      row['initial_skill_level'] = skillLevel.label;
    }
    if (updateSkillRating) {
      row['skill_rating'] = skillRating;
    }
    if (updateDuprId) {
      row['dupr_id'] =
          (duprId != null && duprId.trim().isNotEmpty) ? duprId.trim() : null;
    }
    await _save();
  }

  Future<void> setArchived(String playerId, {required bool archived}) async {
    final db = await _load();
    final row = _list(db, 'players').firstWhere((p) => p['id'] == playerId);
    row['is_archived'] = archived;
    row['archived_at'] =
        archived ? DateTime.now().toUtc().toIso8601String() : null;
    await _save();
  }

  Future<List<Map<String, dynamic>>> fetchPlayerRatingHistory(
    String playerId, {
    String format = 'doubles',
  }) async {
    final db = await _load();
    const calc = EloCalculator();
    final players = _list(db, 'players');
    final playerIds = players.map((p) => p['id'] as String).toList();
    final eloMatches = <EloMatchRecord>[];
    for (final m in _list(db, 'matches')) {
      final parts = (m['participants'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final teamA = parts
          .where((p) => p['side'] == 'A')
          .map((p) => p['player_id'] as String)
          .toList();
      final teamB = parts
          .where((p) => p['side'] == 'B')
          .map((p) => p['player_id'] as String)
          .toList();
      final completedAt = m['completed_at'] != null
          ? (DateTime.tryParse(m['completed_at'] as String) ?? DateTime.utc(1970))
          : DateTime.utc(1970);
      eloMatches.add(EloMatchRecord(
        matchId: m['id'] as String,
        format: (m['format'] as String?) ?? 'doubles',
        isRanked: (m['is_ranked'] as bool?) ?? false,
        status: (m['status'] as String?) ?? 'pending',
        winnerSide: m['winner_side'] as String?,
        teamAPlayerIds: teamA,
        teamBPlayerIds: teamB,
        completedAt: completedAt,
      ));
    }
    final res = calc.recalculateAll(
      playerIds: playerIds,
      matches: eloMatches,
      format: format,
    );
    final sorted = List<EloMatchRecord>.from(eloMatches)
      ..sort((a, b) => a.completedAt.compareTo(b.completedAt));
    var running = 1200;
    final history = <Map<String, dynamic>>[];
    for (final m in sorted) {
      final deltas = res.ratingDeltasByMatch[m.matchId];
      if (deltas == null || !deltas.containsKey(playerId)) continue;
      final delta = deltas[playerId]!;
      final prev = running;
      running += delta;
      history.add({
        'previous_rating': prev,
        'rating_change': delta,
        'new_rating': running,
        'calculated_at': m.completedAt.toIso8601String(),
        'match_id': m.matchId,
      });
    }
    return history;
  }

  Future<List<Map<String, dynamic>>> fetchPlayerMatchHistory(
      String playerId) async {
    final db = await _load();
    final matches = _list(db, 'matches');
    final out = <Map<String, dynamic>>[];

    for (final m in matches.reversed) {
      final parts = (m['participants'] as List<dynamic>? ?? []);
      final mine = parts
          .cast<Map<String, dynamic>>()
          .where((p) => p['player_id'] == playerId)
          .firstOrNull;
      if (mine != null) {
        out.add({
          'side': mine['side'],
          'matches': m,
        });
      }
    }
    return out;
  }

  Future<
      ({
        double avgPointDiff,
        List<({String name, int matches, int wins})> partners,
        List<({String name, int matches, int wins})> opponents,
      })> fetchPlayerDetailedAnalytics(String playerId) async {
    final db = await _load();
    final playersById = {
      for (final p in _list(db, 'players')) p['id'] as String: p
    };
    final matches = _list(db, 'matches');

    var totalDiff = 0;
    var countedDiff = 0;
    final partnerStats = <String, ({String name, int matches, int wins})>{};
    final opponentStats = <String, ({String name, int matches, int wins})>{};

    for (final m in matches) {
      if (m['status'] != 'completed') continue;
      final winnerSide = m['winner_side'] as String?;
      if (winnerSide == null) continue;
      final parts = (m['participants'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final mine =
          parts.where((p) => p['player_id'] == playerId).firstOrNull;
      if (mine == null) continue;

      final mySide = mine['side'] as String;
      final won = mySide == winnerSide;
      final scoreA = (m['team_a_score'] as num?)?.toInt() ?? 0;
      final scoreB = (m['team_b_score'] as num?)?.toInt() ?? 0;
      totalDiff += mySide == 'A' ? (scoreA - scoreB) : (scoreB - scoreA);
      countedDiff++;

      for (final p in parts) {
        final otherId = p['player_id'] as String;
        if (otherId == playerId) continue;
        final otherSide = p['side'] as String;
        final pInfo = playersById[otherId];
        final nick = (pInfo?['nickname'] as String?)?.trim();
        final name = (nick != null && nick.isNotEmpty)
            ? nick
            : ((pInfo?['full_name'] as String?) ?? 'Player');
        if (otherSide == mySide) {
          final cur = partnerStats[otherId];
          partnerStats[otherId] = (
            name: name,
            matches: (cur?.matches ?? 0) + 1,
            wins: (cur?.wins ?? 0) + (won ? 1 : 0),
          );
        } else {
          final cur = opponentStats[otherId];
          opponentStats[otherId] = (
            name: name,
            matches: (cur?.matches ?? 0) + 1,
            wins: (cur?.wins ?? 0) + (won ? 1 : 0),
          );
        }
      }
    }

    final partners = partnerStats.values.toList()
      ..sort((a, b) => b.matches.compareTo(a.matches));
    final opponents = opponentStats.values.toList()
      ..sort((a, b) => b.matches.compareTo(a.matches));

    return (
      avgPointDiff: countedDiff == 0 ? 0.0 : totalDiff / countedDiff,
      partners: partners.take(5).toList(),
      opponents: opponents.take(5).toList(),
    );
  }

  // ---------------------------------------------------------------------------
  // Sessions & Courts
  // ---------------------------------------------------------------------------
  Future<SessionStateData> fetchSessionById(String sessionId) async {
    final db = await _load();
    final row = _list(db, 'sessions')
        .where((s) => s['id'] == sessionId)
        .firstOrNull;
    if (row == null) return const SessionStateData();
    return _hydrateSessionData(db, row);
  }

  Future<SessionStateData> fetchActiveSessionData() async {
    final db = await _load();
    final activeRow = _list(db, 'sessions')
        .where((s) => s['status'] == 'active')
        .lastOrNull;
    if (activeRow == null) return const SessionStateData();
    return _hydrateSessionData(db, activeRow);
  }

  SessionStateData _hydrateSessionData(
    Map<String, dynamic> db,
    Map<String, dynamic> activeRow,
  ) {
    final session = PlayingSession.fromJson(activeRow);
    final playersById = {
      for (final p in _list(db, 'players')) p['id'] as String: p
    };

    final courts = _list(db, 'courts')
        .where((c) => c['session_id'] == session.id)
        .map(Court.fromJson)
        .toList()
      ..sort((a, b) => a.courtNumber.compareTo(b.courtNumber));

    final sessionPlayers = _list(db, 'session_players')
        .where((sp) => sp['session_id'] == session.id)
        .map((sp) {
      final pMap = playersById[sp['player_id'] as String] ??
          {
            'id': sp['player_id'],
            'full_name': 'Unknown',
            'is_archived': false,
            'registered_at': DateTime.now().toUtc().toIso8601String(),
          };
      return SessionPlayer.fromJson({
        ...sp,
        'players': pMap,
      });
    }).toList();

    final matches = _list(db, 'matches')
        .where((m) => m['session_id'] == session.id)
        .toList()
        .reversed
        .map((m) => _hydrateMatch(m, playersById))
        .toList();

    return SessionStateData(
      session: session,
      courts: courts,
      sessionPlayers: sessionPlayers,
      matches: matches,
    );
  }

  MatchRecord _hydrateMatch(
    Map<String, dynamic> m,
    Map<String, Map<String, dynamic>> playersById,
  ) {
    final parts = (m['participants'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map((p) => {
              ...p,
              'players': playersById[p['player_id'] as String] ??
                  {
                    'id': p['player_id'],
                    'full_name': 'Player',
                    'is_archived': false,
                    'registered_at': DateTime.now().toUtc().toIso8601String(),
                  },
            })
        .toList();
    return MatchRecord.fromJson({
      ...m,
      'match_participants': parts,
    });
  }

  String _generateJoinCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random();
    return List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<String> createSession({
    required String name,
    required String format,
    required SessionCategory category,
    required bool isRanked,
    required MatchmakingMode matchmakingMode,
    required String partnerMode,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
    required int bestOf,
    required int restPeriodMinutes,
    int? maxConsecutiveWins = 2,
    int targetMatchMinutes = 15,
    bool autoStage = true,
    SessionFeeMode feeMode = SessionFeeMode.none,
    double feeAmount = 0,
    double courtRentRate = 0,
    double sessionHours = 2.0,
    double extraFees = 0,
    double peakSurchargePerHour = 0,
    int peakStartHour = 18,
    double? peakHoursOverride,
    String currencySymbol = '₱',
    required int courtCount,
    required List<String> playerIds,
  }) async {
    if (courtCount < 1) {
      throw const ValidationException('At least 1 court is required.');
    }
    final db = await _load();
    final now = DateTime.now().toUtc().toIso8601String();
    final sessionId = _uuid.v4();

    _list(db, 'sessions').add({
      'id': sessionId,
      'name': name.trim(),
      'status': 'active',
      'format': format,
      'category': category.dbValue,
      'is_ranked': isRanked,
      'matchmaking_mode': matchmakingMode.dbValue,
      'partner_mode': partnerMode,
      'target_score': targetScore,
      'win_by_two': winByTwo,
      'score_cap': scoreCap,
      'best_of': bestOf,
      'rest_period_minutes': restPeriodMinutes,
      'max_consecutive_wins': maxConsecutiveWins,
      'target_match_minutes': targetMatchMinutes,
      'auto_stage': autoStage,
      'join_code': _generateJoinCode(),
      'allow_self_checkin': true,
      'fee_mode': feeMode.dbValue,
      'fee_amount': feeAmount,
      'court_rent_rate': courtRentRate,
      'session_hours': sessionHours,
      'extra_fees': extraFees,
      'peak_surcharge_per_hour': peakSurchargePerHour,
      'peak_start_hour': peakStartHour,
      'peak_hours_override': peakHoursOverride,
      'currency_symbol': currencySymbol,
      'started_at': now,
    });

    for (var i = 1; i <= courtCount; i++) {
      _list(db, 'courts').add({
        'id': _uuid.v4(),
        'session_id': sessionId,
        'court_number': i,
        'name': 'Court $i',
        'status': 'available',
        'tier': 'open',
        'mode_override': null,
        'current_match_id': null,
      });
    }

    for (final pid in playerIds) {
      _list(db, 'session_players').add({
        'id': _uuid.v4(),
        'session_id': sessionId,
        'player_id': pid,
        'status': 'available',
        'waiting_since': now,
        'last_played_at': null,
        'games_played': 0,
        'consecutive_games': 0,
        'games_offset': 0,
        'partner_group_id': null,
        'payment_status': 'unpaid',
        'amount_paid': 0,
        'is_guest': false,
      });
    }

    await _save();
    return sessionId;
  }

  Future<void> addSessionPlayer(
    String sessionId,
    String playerId, {
    bool isGuest = false,
  }) async {
    final db = await _load();
    final now = DateTime.now().toUtc().toIso8601String();
    final sessionPlayersList = _list(db, 'session_players');
    final existing = sessionPlayersList
        .where((sp) =>
            sp['session_id'] == sessionId && sp['player_id'] == playerId)
        .firstOrNull;
    if (existing != null) {
      if (existing['status'] == 'left_session') {
        existing['status'] = 'available';
      }
      existing['waiting_since'] = now;
    } else {
      // Apply wave-fairness offset when joining an already running session
      final hasCompleted = _list(db, 'matches').any(
        (m) => m['session_id'] == sessionId && m['status'] == 'completed',
      );
      var offset = 0;
      if (hasCompleted) {
        final activeGps = sessionPlayersList
            .where((sp) =>
                sp['session_id'] == sessionId && sp['status'] != 'left_session')
            .map((sp) => (sp['games_played'] as num?)?.toInt() ?? 0)
            .toList()
          ..sort();
        if (activeGps.isNotEmpty) {
          offset = activeGps[activeGps.length ~/ 2];
        }
      }
      sessionPlayersList.add({
        'id': _uuid.v4(),
        'session_id': sessionId,
        'player_id': playerId,
        'status': 'available',
        'waiting_since': now,
        'last_played_at': null,
        'games_played': 0,
        'consecutive_games': 0,
        'games_offset': offset,
        'partner_group_id': null,
        'payment_status': 'unpaid',
        'amount_paid': 0,
        'is_guest': isGuest,
      });
    }
    await _save();
  }

  Future<void> updateCourtConfig(
    Court court, {
    String? name,
    CourtTier? tier,
    MatchmakingMode? modeOverride,
    bool clearModeOverride = false,
  }) async {
    final db = await _load();
    final row = _list(db, 'courts').firstWhere((c) => c['id'] == court.id);
    if (name != null && name.trim().isNotEmpty) {
      row['name'] = name.trim();
    }
    if (tier != null) {
      row['tier'] = tier.dbValue;
    }
    if (clearModeOverride) {
      row['mode_override'] = null;
    } else if (modeOverride != null) {
      row['mode_override'] = modeOverride.dbValue;
    }
    await _save();
  }

  Future<void> substitutePlayerInMatch({
    required String matchId,
    required String outPlayerId,
    required String inPlayerId,
    bool markOutAsResting = true,
  }) async {
    final db = await _load();
    final m = _list(db, 'matches').firstWhere((e) => e['id'] == matchId);
    final parts = (m['participants'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    if (parts.any((p) => p['player_id'] == inPlayerId)) {
      throw const ValidationException('Replacement player is already in this match.');
    }
    final target = parts.where((p) => p['player_id'] == outPlayerId).firstOrNull;
    if (target == null) return;
    target['player_id'] = inPlayerId;

    for (final sp in _list(db, 'session_players')) {
      if (sp['session_id'] != m['session_id']) continue;
      if (sp['player_id'] == outPlayerId) {
        // Preserve waiting_since credit when stepping out / resting
        sp['status'] = markOutAsResting ? 'resting' : 'available';
      } else if (sp['player_id'] == inPlayerId) {
        sp['status'] = 'playing';
      }
    }
    await _save();
  }

  Future<void> linkDuo({
    required String sessionId,
    required String playerIdA,
    required String playerIdB,
  }) async {
    final db = await _load();
    final groupId = _uuid.v4().substring(0, 8);
    for (final sp in _list(db, 'session_players')) {
      if (sp['session_id'] != sessionId) continue;
      if (sp['player_id'] == playerIdA || sp['player_id'] == playerIdB) {
        sp['partner_group_id'] = groupId;
      }
    }
    await _save();
  }

  Future<void> unlinkDuo({
    required String sessionId,
    required String playerId,
  }) async {
    final db = await _load();
    final list = _list(db, 'session_players');
    final target = list
        .where((sp) => sp['session_id'] == sessionId && sp['player_id'] == playerId)
        .firstOrNull;
    final groupId = target?['partner_group_id'] as String?;
    if (groupId == null) return;
    for (final sp in list) {
      if (sp['session_id'] == sessionId && sp['partner_group_id'] == groupId) {
        sp['partner_group_id'] = null;
      }
    }
    await _save();
  }

  Future<void> updatePaymentStatus({
    required String sessionId,
    required String playerId,
    required PaymentStatus status,
    double? amountPaid,
  }) async {
    final db = await _load();
    final sp = _list(db, 'session_players')
        .where((e) => e['session_id'] == sessionId && e['player_id'] == playerId)
        .firstOrNull;
    if (sp == null) return;
    sp['payment_status'] = status.dbValue;
    if (amountPaid != null) {
      sp['amount_paid'] = amountPaid;
    }
    await _save();
  }

  Future<void> updateSessionFees({
    required String sessionId,
    required SessionFeeMode feeMode,
    required double feeAmount,
    double? courtRentRate,
    double? sessionHours,
    double? extraFees,
    double? peakSurchargePerHour,
    int? peakStartHour,
    double? peakHoursOverride,
    bool updatePeakHoursOverride = false,
    String? currencySymbol,
  }) async {
    final db = await _load();
    final s = _list(db, 'sessions').firstWhere((e) => e['id'] == sessionId);
    s['fee_mode'] = feeMode.dbValue;
    s['fee_amount'] = feeAmount;
    if (courtRentRate != null) s['court_rent_rate'] = courtRentRate;
    if (sessionHours != null) s['session_hours'] = sessionHours;
    if (extraFees != null) s['extra_fees'] = extraFees;
    if (peakSurchargePerHour != null) {
      s['peak_surcharge_per_hour'] = peakSurchargePerHour;
    }
    if (peakStartHour != null) s['peak_start_hour'] = peakStartHour;
    if (updatePeakHoursOverride) {
      s['peak_hours_override'] = peakHoursOverride;
    }
    if (currencySymbol != null && currencySymbol.trim().isNotEmpty) {
      s['currency_symbol'] = currencySymbol.trim();
    }
    await _save();
  }

  Future<void> updatePlayerAvailability(
    String sessionId,
    String playerId,
    SessionAttendanceStatus status,
  ) async {
    final db = await _load();
    final sp = _list(db, 'session_players')
        .where((e) => e['session_id'] == sessionId && e['player_id'] == playerId)
        .firstOrNull;
    if (sp != null) {
      sp['status'] = status.dbValue;
      if (status == SessionAttendanceStatus.available ||
          status == SessionAttendanceStatus.waiting) {
        sp['waiting_since'] = DateTime.now().toUtc().toIso8601String();
      }
      await _save();
    }
  }

  Future<void> addCourt(String sessionId, int nextNumber) async {
    final db = await _load();
    _list(db, 'courts').add({
      'id': _uuid.v4(),
      'session_id': sessionId,
      'court_number': nextNumber,
      'name': 'Court $nextNumber',
      'status': 'available',
      'current_match_id': null,
    });
    await _save();
  }

  Future<void> removeCourt(Court court) async {
    if (court.isOccupied || court.currentMatchId != null) {
      throw const ValidationException(
        'Cannot remove an occupied court. Complete, cancel, or reassign its match first.',
      );
    }
    final db = await _load();
    final sessionCourts =
        _list(db, 'courts').where((c) => c['session_id'] == court.sessionId);
    if (sessionCourts.length <= 1) {
      throw const ValidationException(
        'Keep at least 1 court in an active session.',
      );
    }
    _list(db, 'courts').removeWhere((c) => c['id'] == court.id);
    for (final m in _list(db, 'matches')) {
      if (m['court_id'] == court.id) {
        m['court_id'] = null;
      }
    }
    await _save();
  }

  Future<void> setCourtStatus(Court court, CourtStatus status) async {
    if (court.isOccupied) {
      throw const ValidationException(
          'Cannot change status of an occupied court.');
    }
    final db = await _load();
    final row = _list(db, 'courts').firstWhere((c) => c['id'] == court.id);
    row['status'] = status.dbValue;
    await _save();
  }

  Future<String> assignCourt({
    required String sessionId,
    required String courtId,
    required String format,
    required bool isRanked,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
    required int bestOf,
    required List<String> teamAPlayerIds,
    required List<String> teamBPlayerIds,
    bool startImmediately = true,
    String? tournamentId,
  }) async {
    final db = await _load();
    final court = _list(db, 'courts').firstWhere((c) => c['id'] == courtId);
    if (court['status'] != 'available') {
      throw ConflictException('${court['name']} is not available.');
    }

    final allPlayers = {...teamAPlayerIds, ...teamBPlayerIds};
    if (allPlayers.length != teamAPlayerIds.length + teamBPlayerIds.length) {
      throw const ValidationException(
          'A player cannot appear twice in the same match.');
    }

    for (final m in _list(db, 'matches')) {
      if (m['status'] == 'reserved' || m['status'] == 'in_progress') {
        final busy = (m['participants'] as List<dynamic>? ?? [])
            .map((p) => (p as Map<String, dynamic>)['player_id'] as String);
        if (busy.any(allPlayers.contains)) {
          throw const ConflictException(
              'One or more players are already in an active match.');
        }
      }
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final matchId = _uuid.v4();
    final participants = <Map<String, dynamic>>[];
    for (var i = 0; i < teamAPlayerIds.length; i++) {
      participants.add({
        'player_id': teamAPlayerIds[i],
        'side': 'A',
        'slot': i + 1,
      });
    }
    for (var i = 0; i < teamBPlayerIds.length; i++) {
      participants.add({
        'player_id': teamBPlayerIds[i],
        'side': 'B',
        'slot': i + 1,
      });
    }

    _list(db, 'matches').add({
      'id': matchId,
      'session_id': sessionId,
      'tournament_id': tournamentId,
      'court_id': courtId,
      'format': format,
      'is_ranked': isRanked,
      'status': startImmediately ? 'in_progress' : 'reserved',
      'winner_side': null,
      'target_score': targetScore,
      'win_by_two': winByTwo,
      'score_cap': scoreCap,
      'best_of': bestOf,
      'team_a_score': 0,
      'team_b_score': 0,
      'started_at': startImmediately ? now : null,
      'completed_at': null,
      'participants': participants,
    });

    court['status'] = startImmediately ? 'in_progress' : 'reserved';
    court['current_match_id'] = matchId;

    for (final sp in _list(db, 'session_players')) {
      if (sp['session_id'] == sessionId &&
          allPlayers.contains(sp['player_id'])) {
        sp['status'] = 'playing';
      }
    }

    await _save();
    return matchId;
  }

  Future<void> startMatch(String matchId) async {
    final db = await _load();
    final m = _list(db, 'matches').firstWhere((e) => e['id'] == matchId);
    m['status'] = 'in_progress';
    m['started_at'] = DateTime.now().toUtc().toIso8601String();
    if (m['court_id'] != null) {
      final court =
          _list(db, 'courts').firstWhere((c) => c['id'] == m['court_id']);
      court['status'] = 'in_progress';
    }
    await _save();
  }

  Future<void> cancelMatch(String matchId, {String? reason}) async {
    final db = await _load();
    final m = _list(db, 'matches').firstWhere((e) => e['id'] == matchId);
    m['status'] = 'cancelled';
    if (m['court_id'] != null) {
      final court = _list(db, 'courts')
          .where((c) => c['id'] == m['court_id'])
          .firstOrNull;
      if (court != null && court['current_match_id'] == matchId) {
        court['status'] = 'available';
        court['current_match_id'] = null;
      }
    }
    final partIds = (m['participants'] as List<dynamic>? ?? [])
        .map((p) => (p as Map<String, dynamic>)['player_id'] as String)
        .toSet();
    for (final sp in _list(db, 'session_players')) {
      if (sp['session_id'] == m['session_id'] &&
          partIds.contains(sp['player_id']) &&
          sp['status'] == 'playing') {
        sp['status'] = 'available';
      }
    }
    await _save();
  }

  Future<void> endSession(String sessionId) async {
    final db = await _load();
    final hasActive = _list(db, 'matches').any((m) =>
        m['session_id'] == sessionId &&
        (m['status'] == 'in_progress' || m['status'] == 'reserved'));
    if (hasActive) {
      throw const ValidationException(
          'Complete or cancel all active matches before ending the session.');
    }
    final s = _list(db, 'sessions').firstWhere((e) => e['id'] == sessionId);
    s['status'] = 'completed';
    s['ended_at'] = DateTime.now().toUtc().toIso8601String();
    for (final c in _list(db, 'courts')) {
      if (c['session_id'] == sessionId) {
        c['status'] = 'unavailable';
        c['current_match_id'] = null;
      }
    }
    await _save();
  }

  // ---------------------------------------------------------------------------
  // Matches, Scores & Standings
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> completeMatch({
    required String matchId,
    required List<GameScoreInput> games,
    String status = 'completed',
    String? winnerSide,
    bool walkoverCountsForStats = false,
    required String idempotencyKey,
  }) async {
    final db = await _load();
    final replay = _list(db, 'matches')
        .where((m) => m['idempotency_key'] == idempotencyKey)
        .firstOrNull;
    if (replay != null) {
      return {
        'match_id': replay['id'],
        'status': replay['status'],
        'idempotent_replay': true,
      };
    }

    final m = _list(db, 'matches').firstWhere((e) => e['id'] == matchId);
    var aWins = 0;
    var bWins = 0;
    for (final g in games) {
      if (g.teamAScore > g.teamBScore) {
        aWins++;
      } else {
        bWins++;
      }
    }
    final finalWinner = status == 'completed'
        ? (aWins > bWins ? 'A' : 'B')
        : (winnerSide ?? 'A');

    m['status'] = status;
    m['winner_side'] = finalWinner;
    m['team_a_score'] = games.length == 1 ? games.first.teamAScore : aWins;
    m['team_b_score'] = games.length == 1 ? games.first.teamBScore : bWins;
    m['walkover_counts_for_stats'] = walkoverCountsForStats;
    m['idempotency_key'] = idempotencyKey;
    m['completed_at'] = DateTime.now().toUtc().toIso8601String();

    if (m['court_id'] != null) {
      final court = _list(db, 'courts')
          .where((c) => c['id'] == m['court_id'])
          .firstOrNull;
      if (court != null && court['current_match_id'] == matchId) {
        court['status'] = 'available';
        court['current_match_id'] = null;
      }
    }

    final partIds = (m['participants'] as List<dynamic>? ?? [])
        .map((p) => (p as Map<String, dynamic>)['player_id'] as String)
        .toSet();
    final now = DateTime.now().toUtc().toIso8601String();
    for (final sp in _list(db, 'session_players')) {
      if (sp['session_id'] != m['session_id']) continue;
      if (partIds.contains(sp['player_id'])) {
        if (sp['status'] != 'left_session') {
          sp['status'] = 'available';
        }
        sp['waiting_since'] = now;
        sp['last_played_at'] = now;
        sp['games_played'] = ((sp['games_played'] as num?)?.toInt() ?? 0) + 1;
        sp['consecutive_games'] =
            ((sp['consecutive_games'] as num?)?.toInt() ?? 0) + 1;
      } else if (sp['status'] == 'available' || sp['status'] == 'waiting') {
        sp['consecutive_games'] = 0;
      }
    }

    // Advance tournament bracket if applicable
    if (m['tournament_id'] != null) {
      _advanceLocalBracket(db, matchId, finalWinner);
    }

    _recalculateLocalRatings(db, force: true);
    await _save();
    return {
      'match_id': matchId,
      'status': status,
      'winner_side': finalWinner,
      'idempotent_replay': false,
    };
  }

  Future<void> correctMatchResult({
    required String matchId,
    required List<GameScoreInput> games,
  }) async {
    final db = await _load();
    final m = _list(db, 'matches').firstWhere((e) => e['id'] == matchId);
    var aWins = 0;
    var bWins = 0;
    for (final g in games) {
      if (g.teamAScore > g.teamBScore) {
        aWins++;
      } else {
        bWins++;
      }
    }
    final newWinner = aWins > bWins ? 'A' : 'B';
    m['winner_side'] = newWinner;
    m['team_a_score'] = games.length == 1 ? games.first.teamAScore : aWins;
    m['team_b_score'] = games.length == 1 ? games.first.teamBScore : bWins;
    if (m['tournament_id'] != null) {
      _advanceLocalBracket(db, matchId, newWinner);
    }
    _recalculateLocalRatings(db, force: true);
    await _save();
  }

  Future<List<MatchRecord>> fetchMatchHistory({int limit = 100}) async {
    final db = await _load();
    final playersById = {
      for (final p in _list(db, 'players')) p['id'] as String: p
    };
    return _list(db, 'matches')
        .where((m) => const ['completed', 'walkover', 'forfeit', 'cancelled']
            .contains(m['status']))
        .toList()
        .reversed
        .take(limit)
        .map((m) => _hydrateMatch(m, playersById))
        .toList();
  }

  Future<List<LeaderboardEntry>> fetchLeaderboard({
    required String format,
    required String period,
    String? sessionId,
  }) async {
    final db = await _load();
    final players =
        _list(db, 'players').where((p) => !(p['is_archived'] as bool? ?? false));
    final matches = _list(db, 'matches');

    final nowLocal = DateTime.now();
    final monthStartUtc = DateTime(nowLocal.year, nowLocal.month, 1).toUtc();

    final stats = <String, List<bool>>{};
    for (final m in matches.reversed) {
      if (m['format'] != format) continue;
      if (m['status'] != 'completed') continue;
      if (period == 'session' && m['session_id'] != sessionId) continue;
      if (period == 'monthly' && m['completed_at'] != null) {
        final dt = DateTime.tryParse(m['completed_at'] as String);
        if (dt != null && dt.isBefore(monthStartUtc)) continue;
      }
      final winnerSide = m['winner_side'] as String?;
      if (winnerSide == null) continue;
      for (final p in (m['participants'] as List<dynamic>? ?? [])) {
        final pm = p as Map<String, dynamic>;
        stats.putIfAbsent(pm['player_id'] as String, () => []).add(
              pm['side'] == winnerSide,
            );
      }
    }

    _recalculateLocalRatings(db);

    final entries = <LeaderboardEntry>[];
    for (final p in players) {
      final pid = p['id'] as String;
      final res = stats[pid] ?? [];
      final wins = res.where((w) => w).length;
      final losses = res.length - wins;
      final form = res.take(5).map((w) => w ? 'W' : 'L').join();
      var streak = 0;
      for (final w in res) {
        if (w) {
          streak++;
        } else {
          break;
        }
      }
      final ratingsList = (p['player_ratings'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final rMap = ratingsList.where((r) => r['format'] == format).firstOrNull;
      final rating = (rMap?['rating'] as num?)?.toInt() ?? 1200;
      final highestRating = (rMap?['highest_rating'] as num?)?.toInt() ?? rating;
      final rankedPlayed =
          (rMap?['ranked_matches_played'] as num?)?.toInt() ?? 0;

      entries.add(LeaderboardEntry(
        playerId: pid,
        fullName: p['full_name'] as String,
        nickname: p['nickname'] as String?,
        rating: rating,
        highestRating: highestRating,
        rankedMatchesPlayed: rankedPlayed,
        matchesPlayed: res.length,
        wins: wins,
        losses: losses,
        winPercentage: res.isEmpty ? 0.0 : (wins / res.length) * 100.0,
        recentForm: form,
        currentStreak: streak,
      ));
    }
    entries.sort((a, b) => b.rating.compareTo(a.rating));
    return entries;
  }

  // ---------------------------------------------------------------------------
  // Tournaments
  // ---------------------------------------------------------------------------
  Future<List<TournamentSummary>> fetchTournaments() async {
    final db = await _load();
    return _list(db, 'tournaments')
        .reversed
        .map(TournamentSummary.fromJson)
        .toList();
  }

  Future<String> createTournament({
    required String name,
    required String format,
    required String matchFormat,
    required String seedingMode,
    required bool hasThirdPlace,
    required bool isRanked,
    required int targetScore,
    required bool winByTwo,
    required List<List<Player>> teamPlayersList,
  }) async {
    final db = await _load();
    final tId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final gen = const TournamentGenerator();

    _recalculateLocalRatings(db);
    final ratingByPlayerId = <String, int>{};
    for (final p in _list(db, 'players')) {
      final pid = p['id'] as String;
      final rList = (p['player_ratings'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final rMap = rList.where((r) => r['format'] == matchFormat).firstOrNull;
      ratingByPlayerId[pid] = (rMap?['rating'] as num?)?.toInt() ?? 1200;
    }

    final teamsMap = <String, Map<String, dynamic>>{};
    final competitors = <TournamentCompetitor>[];

    for (final group in teamPlayersList) {
      final teamId = _uuid.v4();
      final teamName = group.map((p) => p.shortName).join(' & ');
      final avgRating = group.isEmpty
          ? 1200.0
          : group.fold<int>(
                0,
                (s, p) => s + (ratingByPlayerId[p.id] ?? p.ratingFor(matchFormat)),
              ) /
              group.length;
      teamsMap[teamId] = {
        'id': teamId,
        'name': teamName,
        'player_ids': group.map((p) => p.id).toList(),
      };
      competitors.add(TournamentCompetitor(
        teamId: teamId,
        name: teamName,
        playerIds: group.map((p) => p.id).toList(),
        averageRating: avgRating,
      ));
    }

    final seeded = gen.seedCompetitors(competitors, seedingMode: seedingMode);
    for (var i = 0; i < seeded.length; i++) {
      teamsMap[seeded[i].teamId]!['seed'] = i + 1;
    }

    final bracketEntries = <Map<String, dynamic>>[];
    if (format == 'single_elimination' || format == 'double_elimination') {
      final nodes = format == 'double_elimination'
          ? gen.generateDoubleElimination(seeded)
          : gen.generateSingleElimination(seeded, hasThirdPlace: hasThirdPlace);
      final idByKey = <String, String>{};
      final maxRound =
          nodes.map((n) => n.roundNumber).reduce((a, b) => a > b ? a : b);
      for (var r = maxRound; r >= 1; r--) {
        for (final n in nodes.where((e) => e.roundNumber == r)) {
          final id = _uuid.v4();
          idByKey['${n.roundNumber}_${n.matchIndex}_${n.isThirdPlace}'] = id;
          final nextId = n.nextRoundNumber != null
              ? idByKey['${n.nextRoundNumber}_${n.nextMatchIndex}_false']
              : null;
          final loserNextId = n.loserNextRoundNumber != null
              ? idByKey['${n.loserNextRoundNumber}_${n.loserNextMatchIndex}_false']
              : null;
          bracketEntries.add({
            'id': id,
            'tournament_id': tId,
            'round_number': n.roundNumber,
            'match_index': n.matchIndex,
            'is_third_place': n.isThirdPlace,
            'bracket_side': n.bracketSide,
            'is_bracket_reset': false,
            'match_id': null,
            'team_a_id': n.teamAId,
            'team_b_id': n.teamBId,
            'winner_team_id': n.winnerTeamId,
            'is_bye': n.isBye,
            'next_bracket_entry_id': nextId,
            'next_slot': n.nextSlot,
            'loser_next_bracket_entry_id': loserNextId,
            'loser_next_slot': n.loserNextSlot,
          });
        }
      }
    } else if (format == 'round_robin') {
      final pairings = gen.generateRoundRobin(seeded);
      for (var i = 0; i < pairings.length; i++) {
        final p = pairings[i];
        bracketEntries.add({
          'id': _uuid.v4(),
          'tournament_id': tId,
          'round_number': p.roundNumber,
          'match_index': i,
          'is_third_place': false,
          'bracket_side': 'round_robin',
          'match_id': null,
          'team_a_id': p.teamAId,
          'team_b_id': p.teamBId,
          'winner_team_id': null,
          'is_bye': false,
        });
      }
    } else if (format == 'rotating_round_robin') {
      // Players entered individually as 1-player competitors
      final nameByTeamId = {for (final c in seeded) c.teamId: c.name};
      final playerIdsByTeamId = {
        for (final c in seeded) c.teamId: c.playerIds,
      };
      final mixerMatches = gen.generateRotatingPartnerRoundRobin(seeded);
      for (var i = 0; i < mixerMatches.length; i++) {
        final m = mixerMatches[i];
        final sideAId = _uuid.v4();
        final sideBId = _uuid.v4();
        final sideAPlayers =
            m.teamAPlayerIds.expand((id) => playerIdsByTeamId[id] ?? []).cast<String>().toList();
        final sideBPlayers =
            m.teamBPlayerIds.expand((id) => playerIdsByTeamId[id] ?? []).cast<String>().toList();
        teamsMap[sideAId] = {
          'id': sideAId,
          'name': m.teamAPlayerIds.map((id) => nameByTeamId[id] ?? '').join(' & '),
          'player_ids': sideAPlayers,
        };
        teamsMap[sideBId] = {
          'id': sideBId,
          'name': m.teamBPlayerIds.map((id) => nameByTeamId[id] ?? '').join(' & '),
          'player_ids': sideBPlayers,
        };
        bracketEntries.add({
          'id': _uuid.v4(),
          'tournament_id': tId,
          'round_number': m.roundNumber,
          'match_index': i,
          'is_third_place': false,
          'bracket_side': 'mixer',
          'match_id': null,
          'team_a_id': sideAId,
          'team_b_id': sideBId,
          'winner_team_id': null,
          'is_bye': false,
        });
      }
    }

    _list(db, 'tournaments').add({
      'id': tId,
      'name': name.trim(),
      'format': format,
      'match_format': matchFormat,
      'seeding_mode': seedingMode,
      'status': 'in_progress',
      'has_third_place': hasThirdPlace,
      'is_ranked': isRanked,
      'target_score': targetScore,
      'win_by_two': winByTwo,
      'champion_team_id': null,
      'created_at': now,
      'teams': teamsMap,
      'bracket_entries': bracketEntries,
    });

    await _save();
    return tId;
  }

  Future<TournamentDetailData> fetchTournamentDetail(
      String tournamentId) async {
    final db = await _load();
    final tRow =
        _list(db, 'tournaments').firstWhere((t) => t['id'] == tournamentId);
    final teamsRaw = (tRow['teams'] as Map<String, dynamic>? ?? {});
    final teams = <String, TournamentTeam>{};
    teamsRaw.forEach((id, raw) {
      final map = raw as Map<String, dynamic>;
      teams[id] = TournamentTeam(
        id: id,
        name: map['name'] as String,
        playerIds: List<String>.from(map['player_ids'] as List),
        seed: (map['seed'] as num?)?.toInt(),
      );
    });

    final matchesById = {
      for (final m in _list(db, 'matches')) m['id'] as String: m
    };
    final entries = (tRow['bracket_entries'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map((be) {
      final m = be['match_id'] != null ? matchesById[be['match_id']] : null;
      return BracketEntryNode.fromJson({
        ...be,
        if (m != null)
          'matches': {
            'team_a_score': m['team_a_score'],
            'team_b_score': m['team_b_score'],
            'status': m['status'],
          },
      });
    }).toList()
      ..sort((a, b) {
        final r = a.roundNumber.compareTo(b.roundNumber);
        return r != 0 ? r : a.matchIndex.compareTo(b.matchIndex);
      });

    return TournamentDetailData(
      tournament: TournamentSummary.fromJson(tRow),
      teams: teams,
      bracketEntries: entries,
    );
  }

  Future<String> ensureMatchForBracketNode({
    required TournamentSummary tournament,
    required BracketEntryNode node,
    required TournamentTeam teamA,
    required TournamentTeam teamB,
  }) async {
    if (node.matchId != null) return node.matchId!;
    final db = await _load();
    final matchId = _uuid.v4();
    final participants = <Map<String, dynamic>>[];
    for (var i = 0; i < teamA.playerIds.length; i++) {
      participants.add({
        'player_id': teamA.playerIds[i],
        'side': 'A',
        'slot': i + 1,
      });
    }
    for (var i = 0; i < teamB.playerIds.length; i++) {
      participants.add({
        'player_id': teamB.playerIds[i],
        'side': 'B',
        'slot': i + 1,
      });
    }

    _list(db, 'matches').add({
      'id': matchId,
      'session_id': null,
      'tournament_id': tournament.id,
      'court_id': null,
      'format': tournament.matchFormat,
      'is_ranked': tournament.isRanked,
      'status': 'in_progress',
      'target_score': tournament.targetScore,
      'win_by_two': tournament.winByTwo,
      'score_cap': tournament.scoreCap,
      'best_of': tournament.bestOf,
      'team_a_score': 0,
      'team_b_score': 0,
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'participants': participants,
    });

    final tRow =
        _list(db, 'tournaments').firstWhere((t) => t['id'] == tournament.id);
    final entries = (tRow['bracket_entries'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final be = entries.firstWhere((e) => e['id'] == node.id);
    be['match_id'] = matchId;

    await _save();
    return matchId;
  }

  void _advanceLocalBracket(
    Map<String, dynamic> db,
    String matchId,
    String winnerSide,
  ) {
    for (final t in _list(db, 'tournaments')) {
      final entries = (t['bracket_entries'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final be =
          entries.where((e) => e['match_id'] == matchId).firstOrNull;
      if (be == null) continue;
      final winnerTeamId =
          winnerSide == 'A' ? be['team_a_id'] : be['team_b_id'];
      final loserTeamId =
          winnerSide == 'A' ? be['team_b_id'] : be['team_a_id'];
      be['winner_team_id'] = winnerTeamId;

      final nextId = be['next_bracket_entry_id'] as String?;
      if (nextId != null) {
        final next = entries.where((e) => e['id'] == nextId).firstOrNull;
        if (next != null) {
          if (be['next_slot'] == 'A') next['team_a_id'] = winnerTeamId;
          if (be['next_slot'] == 'B') next['team_b_id'] = winnerTeamId;
        }
      } else if (!(be['is_third_place'] as bool? ?? false)) {
        // Grand Finals Bracket Reset for Double Elimination:
        // If Losers Champion (slot B) beats Winners Champion (slot A) in Match 1,
        // spawn a deciding Reset match!
        final isDoubleElimFinals = t['format'] == 'double_elimination' &&
            be['bracket_side'] == 'finals' &&
            !(be['is_bracket_reset'] as bool? ?? false);
        final hasResetAlready =
            entries.any((e) => (e['is_bracket_reset'] as bool? ?? false));
        if (isDoubleElimFinals && winnerSide == 'B' && !hasResetAlready) {
          entries.add({
            'id': _uuid.v4(),
            'tournament_id': t['id'],
            'round_number': ((be['round_number'] as num).toInt()) + 1,
            'match_index': 0,
            'is_third_place': false,
            'bracket_side': 'finals',
            'is_bracket_reset': true,
            'match_id': null,
            'team_a_id': be['team_a_id'],
            'team_b_id': be['team_b_id'],
            'winner_team_id': null,
            'is_bye': false,
          });
          t['status'] = 'in_progress';
          t['champion_team_id'] = null;
        } else {
          t['champion_team_id'] = winnerTeamId;
          t['status'] = 'completed';
        }
      }

      // Drop losing team into Losers Bracket if applicable
      final loserNextId = be['loser_next_bracket_entry_id'] as String?;
      if (loserNextId != null && loserTeamId != null) {
        final loserNext =
            entries.where((e) => e['id'] == loserNextId).firstOrNull;
        if (loserNext != null) {
          if (be['loser_next_slot'] == 'A') {
            loserNext['team_a_id'] = loserTeamId;
          }
          if (be['loser_next_slot'] == 'B') {
            loserNext['team_b_id'] = loserTeamId;
          }
        }
      }
    }
  }
}
