import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/rankings/domain/leaderboard_entry.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final rankingsRepositoryProvider = Provider<RankingsRepository>((ref) {
  final isLocal = ref.watch(localModeProvider).value ?? false;
  return RankingsRepository(
    ref.watch(supabaseClientProvider),
    localDb: ref.watch(localDatabaseProvider),
    useLocalMode: isLocal,
  );
});

class RankingsRepository {
  RankingsRepository(
    this._client, {
    LocalDatabaseService? localDb,
    this.useLocalMode = false,
  }) : _localDb = localDb;

  final SupabaseClient? _client;
  final LocalDatabaseService? _localDb;
  final bool useLocalMode;

  Future<List<LeaderboardEntry>> fetchLeaderboard({
    required String format,
    required String period,
    String? sessionId,
    int minMatches = 0,
  }) async {
    if (useLocalMode) {
      return _localDb!.fetchLeaderboard(
        format: format,
        period: period,
        sessionId: sessionId,
      );
    }
    try {
      final rows = await _client!.rpc('get_leaderboard', params: {
        'p_format': format,
        'p_period': period,
        'p_session_id': sessionId,
        'p_min_matches': minMatches,
      }) as List<dynamic>;

      return rows
          .map((e) =>
              LeaderboardEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
