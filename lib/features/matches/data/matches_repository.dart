import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final matchesRepositoryProvider = Provider<MatchesRepository>((ref) {
  final isLocal = ref.watch(localModeProvider).value ?? false;
  return MatchesRepository(
    ref.watch(supabaseClientProvider),
    localDb: ref.watch(localDatabaseProvider),
    useLocalMode: isLocal,
  );
});

class MatchesRepository {
  MatchesRepository(
    this._client, {
    LocalDatabaseService? localDb,
    this.useLocalMode = false,
  }) : _localDb = localDb;

  final SupabaseClient? _client;
  final LocalDatabaseService? _localDb;
  final bool useLocalMode;

  Future<Map<String, dynamic>> completeMatch({
    required String matchId,
    required List<GameScoreInput> games,
    String status = 'completed',
    String? winnerSide,
    bool walkoverCountsForStats = false,
    required String idempotencyKey,
  }) async {
    if (useLocalMode) {
      return _localDb!.completeMatch(
        matchId: matchId,
        games: games,
        status: status,
        winnerSide: winnerSide,
        walkoverCountsForStats: walkoverCountsForStats,
        idempotencyKey: idempotencyKey,
      );
    }
    try {
      final result = await _client!.rpc('complete_match', params: {
        'p_match_id': matchId,
        'p_games': games.map((g) => g.toJson()).toList(),
        'p_status': status,
        'p_winner_side': winnerSide,
        'p_walkover_counts': walkoverCountsForStats,
        'p_idempotency_key': idempotencyKey,
      });
      return Map<String, dynamic>.from(result as Map);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> correctMatchResult({
    required String matchId,
    required List<GameScoreInput> games,
    bool forceDownstream = false,
  }) async {
    if (useLocalMode) {
      await _localDb!.correctMatchResult(matchId: matchId, games: games);
      return;
    }
    try {
      await _client!.rpc('correct_match_result', params: {
        'p_match_id': matchId,
        'p_games': games.map((g) => g.toJson()).toList(),
        'p_force_downstream': forceDownstream,
      });
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> recalculateRatings(String format) async {
    if (useLocalMode) return;
    try {
      await _client!.rpc('recalculate_ratings', params: {'p_format': format});
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<List<MatchRecord>> fetchMatchHistory({int limit = 100}) async {
    if (useLocalMode) {
      return _localDb!.fetchMatchHistory(limit: limit);
    }
    try {
      final rows = await _client!
          .from('matches')
          .select('''
            id, session_id, tournament_id, court_id, format, is_ranked,
            status, winner_side, target_score, win_by_two, score_cap,
            best_of, team_a_score, team_b_score, started_at, completed_at,
            match_participants(
              side, slot,
              players(
                id, full_name, nickname, avatar_url, gender, initial_skill_level,
                is_archived, registered_at, created_at
              )
            )
          ''')
          .inFilter('status', ['completed', 'walkover', 'forfeit', 'cancelled'])
          .order('completed_at', ascending: false)
          .limit(limit);

      return rows.map(MatchRecord.fromJson).toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
