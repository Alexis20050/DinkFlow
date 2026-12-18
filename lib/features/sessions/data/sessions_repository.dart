import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final sessionsRepositoryProvider = Provider<SessionsRepository>((ref) {
  final isLocal = ref.watch(localModeProvider).value ?? false;
  return SessionsRepository(
    ref.watch(supabaseClientProvider),
    localDb: ref.watch(localDatabaseProvider),
    useLocalMode: isLocal,
  );
});

class SessionsRepository {
  SessionsRepository(
    this._client, {
    LocalDatabaseService? localDb,
    this.useLocalMode = false,
  }) : _localDb = localDb;

  final SupabaseClient? _client;
  final LocalDatabaseService? _localDb;
  final bool useLocalMode;

  Future<SessionStateData> fetchActiveSessionData() async {
    if (useLocalMode) {
      return _localDb!.fetchActiveSessionData();
    }
    try {
      final sessionRow = await _client!
          .from('sessions')
          .select()
          .eq('status', 'active')
          .order('started_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (sessionRow == null) {
        return const SessionStateData();
      }

      final session = PlayingSession.fromJson(sessionRow);

      final courtsRows = await _client
          .from('courts')
          .select()
          .eq('session_id', session.id)
          .order('court_number', ascending: true);

      final spRows = await _client
          .from('session_players')
          .select('''
            id, session_id, player_id, status, waiting_since,
            last_played_at, games_played, consecutive_games,
            players!inner(
              id, full_name, nickname, avatar_url, gender, initial_skill_level,
              is_archived, registered_at, created_at,
              player_ratings(format, rating, highest_rating, ranked_matches_played)
            )
          ''')
          .eq('session_id', session.id);

      final matchRows = await _client
          .from('matches')
          .select('''
            id, session_id, tournament_id, court_id, format, is_ranked,
            status, winner_side, target_score, win_by_two, score_cap,
            best_of, team_a_score, team_b_score, started_at, completed_at,
            match_participants(
              side, slot,
              players(
                id, full_name, nickname, avatar_url, gender, initial_skill_level,
                is_archived, registered_at, created_at,
                player_ratings(format, rating, highest_rating, ranked_matches_played)
              )
            )
          ''')
          .eq('session_id', session.id)
          .order('created_at', ascending: false);

      return SessionStateData(
        session: session,
        courts: courtsRows.map(Court.fromJson).toList(),
        sessionPlayers: spRows.map(SessionPlayer.fromJson).toList(),
        matches: matchRows.map(MatchRecord.fromJson).toList(),
      );
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<String> createSession({
    required String name,
    required String format,
    SessionCategory category = SessionCategory.open,
    required bool isRanked,
    required MatchmakingMode matchmakingMode,
    required String partnerMode,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
    required int bestOf,
    required int restPeriodMinutes,
    required int courtCount,
    required List<String> playerIds,
  }) async {
    if (useLocalMode) {
      return _localDb!.createSession(
        name: name,
        format: format,
        category: category,
        isRanked: isRanked,
        matchmakingMode: matchmakingMode,
        partnerMode: partnerMode,
        targetScore: targetScore,
        winByTwo: winByTwo,
        scoreCap: scoreCap,
        bestOf: bestOf,
        restPeriodMinutes: restPeriodMinutes,
        courtCount: courtCount,
        playerIds: playerIds,
      );
    }
    try {
      final result = await _client!.rpc('create_session', params: {
        'p_name': name,
        'p_format': format,
        'p_category': category.dbValue,
        'p_is_ranked': isRanked,
        'p_matchmaking_mode': matchmakingMode.dbValue,
        'p_partner_mode': partnerMode,
        'p_target_score': targetScore,
        'p_win_by_two': winByTwo,
        'p_score_cap': scoreCap,
        'p_best_of': bestOf,
        'p_rest_period_minutes': restPeriodMinutes,
        'p_court_count': courtCount,
        'p_player_ids': playerIds,
      });
      return result as String;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> addSessionPlayer(String sessionId, String playerId) async {
    if (useLocalMode) {
      await _localDb!.addSessionPlayer(sessionId, playerId);
      return;
    }
    try {
      await _client!.rpc('add_session_player', params: {
        'p_session_id': sessionId,
        'p_player_id': playerId,
      });
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> updatePlayerAvailability(
    String sessionId,
    String playerId,
    SessionAttendanceStatus status,
  ) async {
    if (useLocalMode) {
      await _localDb!.updatePlayerAvailability(sessionId, playerId, status);
      return;
    }
    try {
      await _client!.rpc('update_player_availability', params: {
        'p_session_id': sessionId,
        'p_player_id': playerId,
        'p_status': status.dbValue,
      });
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> addCourt(String sessionId, int nextNumber) async {
    if (useLocalMode) {
      await _localDb!.addCourt(sessionId, nextNumber);
      return;
    }
    try {
      await _client!.from('courts').insert({
        'session_id': sessionId,
        'court_number': nextNumber,
        'name': 'Court $nextNumber',
        'status': 'available',
      });
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> removeCourt(Court court) async {
    if (useLocalMode) {
      await _localDb!.removeCourt(court);
      return;
    }
    if (court.isOccupied || court.currentMatchId != null) {
      throw const ValidationException(
        'Cannot remove an occupied court. Complete, cancel, or reassign its match first.',
      );
    }
    try {
      await _client!.from('courts').delete().eq('id', court.id);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> setCourtStatus(Court court, CourtStatus status) async {
    if (useLocalMode) {
      await _localDb!.setCourtStatus(court, status);
      return;
    }
    if (court.isOccupied) {
      throw const ValidationException(
        'Cannot change status of an occupied court.',
      );
    }
    try {
      await _client!
          .from('courts')
          .update({'status': status.dbValue}).eq('id', court.id);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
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
    if (useLocalMode) {
      return _localDb!.assignCourt(
        sessionId: sessionId,
        courtId: courtId,
        format: format,
        isRanked: isRanked,
        targetScore: targetScore,
        winByTwo: winByTwo,
        scoreCap: scoreCap,
        bestOf: bestOf,
        teamAPlayerIds: teamAPlayerIds,
        teamBPlayerIds: teamBPlayerIds,
        startImmediately: startImmediately,
        tournamentId: tournamentId,
      );
    }
    try {
      final res = await _client!.rpc('assign_court', params: {
        'p_session_id': sessionId,
        'p_court_id': courtId,
        'p_format': format,
        'p_is_ranked': isRanked,
        'p_target_score': targetScore,
        'p_win_by_two': winByTwo,
        'p_score_cap': scoreCap,
        'p_best_of': bestOf,
        'p_team_a_player_ids': teamAPlayerIds,
        'p_team_b_player_ids': teamBPlayerIds,
        'p_start_immediately': startImmediately,
        'p_tournament_id': tournamentId,
      });
      return res as String;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> startMatch(String matchId) async {
    if (useLocalMode) {
      await _localDb!.startMatch(matchId);
      return;
    }
    try {
      await _client!.rpc('start_match', params: {'p_match_id': matchId});
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> cancelMatch(String matchId, {String? reason}) async {
    if (useLocalMode) {
      await _localDb!.cancelMatch(matchId, reason: reason);
      return;
    }
    try {
      await _client!.rpc('cancel_match', params: {
        'p_match_id': matchId,
        'p_reason': reason,
      });
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> endSession(String sessionId) async {
    if (useLocalMode) {
      await _localDb!.endSession(sessionId);
      return;
    }
    try {
      await _client!.rpc('end_session', params: {'p_session_id': sessionId});
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
