import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final playersRepositoryProvider = Provider<PlayersRepository>((ref) {
  final isLocal = ref.watch(localModeProvider).value ?? false;
  return PlayersRepository(
    ref.watch(supabaseClientProvider),
    localDb: ref.watch(localDatabaseProvider),
    useLocalMode: isLocal,
  );
});

class PlayersRepository {
  PlayersRepository(
    this._client, {
    LocalDatabaseService? localDb,
    this.useLocalMode = false,
  }) : _localDb = localDb;

  final SupabaseClient? _client;
  final LocalDatabaseService? _localDb;
  final bool useLocalMode;

  Future<List<Player>> fetchPlayers({bool includeArchived = true}) async {
    if (useLocalMode) {
      return _localDb!.fetchPlayers(includeArchived: includeArchived);
    }
    try {
      var query = _client!.from('players').select('''
        id, full_name, nickname, avatar_url, gender, initial_skill_level,
        is_archived, archived_at, registered_at, created_at,
        player_ratings (format, rating, highest_rating, ranked_matches_played)
      ''');

      if (!includeArchived) {
        query = query.eq('is_archived', false);
      }

      final rows = await query.order('full_name', ascending: true);

      // Compute W/L from authoritative completed matches
      final statsRows = await _client
          .from('match_participants')
          .select('player_id, side, matches!inner(status, winner_side, completed_at, walkover_counts_for_stats)');

      final Map<String, List<({bool won, DateTime? completedAt})>> byPlayer = {};
      for (final row in statsRows) {
        final m = row['matches'] as Map<String, dynamic>;
        final status = m['status'] as String;
        final walkoverCounts = (m['walkover_counts_for_stats'] as bool?) ?? false;
        final counts = status == 'completed' ||
            ((status == 'walkover' || status == 'forfeit') && walkoverCounts);
        if (!counts) continue;

        final winnerSide = m['winner_side'] as String?;
        if (winnerSide == null) continue;

        final pid = row['player_id'] as String;
        final side = row['side'] as String;
        final completedAt = m['completed_at'] != null
            ? DateTime.tryParse(m['completed_at'] as String)
            : null;
        byPlayer.putIfAbsent(pid, () => []).add((
          won: side == winnerSide,
          completedAt: completedAt,
        ));
      }

      return rows.map((row) {
        final pid = row['id'] as String;
        final history = byPlayer[pid] ?? [];
        history.sort((a, b) => (b.completedAt ?? DateTime(1970))
            .compareTo(a.completedAt ?? DateTime(1970)));
        final wins = history.where((e) => e.won).length;
        final losses = history.length - wins;
        int streak = 0;
        for (final h in history) {
          if (h.won) {
            streak++;
          } else {
            break;
          }
        }
        return Player.fromJson(
          row,
          totalMatches: history.length,
          wins: wins,
          losses: losses,
          currentStreak: streak,
        );
      }).toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<List<Player>> findPotentialDuplicates(
    String fullName, {
    String? excludePlayerId,
  }) async {
    if (useLocalMode) {
      return _localDb!.findPotentialDuplicates(
        fullName,
        excludePlayerId: excludePlayerId,
      );
    }
    try {
      final normalized = fullName.trim().toLowerCase();
      if (normalized.isEmpty) return [];

      final rows = await _client!
          .from('players')
          .select('id, full_name, nickname, initial_skill_level, is_archived, registered_at, created_at')
          .ilike('full_name', normalized);

      return rows
          .where((r) => r['id'] != excludePlayerId)
          .map((r) => Player.fromJson(r))
          .toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<Player> createPlayer({
    required String fullName,
    String? nickname,
    PlayerGender gender = PlayerGender.male,
    SkillLevel skillLevel = SkillLevel.intermediate,
    double? skillRating,
    String? duprId,
    int? initialSinglesRating,
    int? initialDoublesRating,
  }) async {
    if (useLocalMode) {
      return _localDb!.createPlayer(
        fullName: fullName,
        nickname: nickname,
        gender: gender,
        skillLevel: skillLevel,
        skillRating: skillRating,
        duprId: duprId,
      );
    }
    try {
      final inserted = await _client!
          .from('players')
          .insert({
            'full_name': fullName.trim(),
            'nickname': (nickname != null && nickname.trim().isNotEmpty)
                ? nickname.trim()
                : null,
            'gender': gender.dbValue,
            'initial_skill_level': skillLevel.label,
          })
          .select()
          .single();

      final playerId = inserted['id'] as String;

      if (initialSinglesRating != null) {
        await _client.from('player_ratings').update({
          'rating': initialSinglesRating,
          'highest_rating': initialSinglesRating,
        }).eq('player_id', playerId).eq('format', 'singles');
      }
      if (initialDoublesRating != null) {
        await _client.from('player_ratings').update({
          'rating': initialDoublesRating,
          'highest_rating': initialDoublesRating,
        }).eq('player_id', playerId).eq('format', 'doubles');
      }

      final all = await fetchPlayers();
      return all.firstWhere((p) => p.id == playerId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<int> createPlayersBatch(
    List<({String fullName, String? nickname, PlayerGender gender})> entries,
  ) async {
    if (useLocalMode) {
      return _localDb!.createPlayersBatch(entries);
    }
    try {
      final payload = entries
          .where((e) => e.fullName.trim().isNotEmpty)
          .map((e) => {
                'full_name': e.fullName.trim(),
                'nickname': (e.nickname != null && e.nickname!.trim().isNotEmpty)
                    ? e.nickname!.trim()
                    : null,
                'gender': e.gender.dbValue,
              })
          .toList();

      if (payload.isEmpty) return 0;

      await _client!.from('players').insert(payload);
      return payload.length;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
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
    if (useLocalMode) {
      await _localDb!.updatePlayer(
        playerId: playerId,
        fullName: fullName,
        nickname: nickname,
        gender: gender,
        skillLevel: skillLevel,
        skillRating: skillRating,
        updateSkillRating: updateSkillRating,
        duprId: duprId,
        updateDuprId: updateDuprId,
      );
      return;
    }
    try {
      await _client!.from('players').update({
        'full_name': fullName.trim(),
        'nickname': (nickname != null && nickname.trim().isNotEmpty)
            ? nickname.trim()
            : null,
        'gender': gender.dbValue,
        if (skillLevel != null) 'initial_skill_level': skillLevel.label,
        if (updateSkillRating) 'skill_rating': skillRating,
        if (updateDuprId)
          'dupr_id':
              (duprId != null && duprId.trim().isNotEmpty) ? duprId.trim() : null,
      }).eq('id', playerId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> setArchived(String playerId, {required bool archived}) async {
    if (useLocalMode) {
      await _localDb!.setArchived(playerId, archived: archived);
      return;
    }
    try {
      await _client!.from('players').update({
        'is_archived': archived,
        'archived_at': archived ? DateTime.now().toUtc().toIso8601String() : null,
      }).eq('id', playerId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<List<Map<String, dynamic>>> fetchPlayerRatingHistory(
    String playerId, {
    String format = 'doubles',
  }) async {
    if (useLocalMode) {
      return _localDb!.fetchPlayerRatingHistory(playerId, format: format);
    }
    try {
      return await _client!
          .from('rating_history')
          .select('previous_rating, rating_change, new_rating, k_factor, calculated_at, match_id')
          .eq('player_id', playerId)
          .eq('format', format)
          .order('calculated_at', ascending: true);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<List<Map<String, dynamic>>> fetchPlayerMatchHistory(
    String playerId,
  ) async {
    if (useLocalMode) {
      return _localDb!.fetchPlayerMatchHistory(playerId);
    }
    try {
      return await _client!
          .from('match_participants')
          .select('''
            side, rating_before,
            matches!inner(
              id, format, is_ranked, status, winner_side,
              team_a_score, team_b_score, completed_at,
              sessions(name)
            )
          ''')
          .eq('player_id', playerId)
          .order('matches(completed_at)', ascending: false)
          .limit(50);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<
      ({
        double avgPointDiff,
        List<({String name, int matches, int wins})> partners,
        List<({String name, int matches, int wins})> opponents,
      })> fetchPlayerDetailedAnalytics(String playerId) async {
    if (useLocalMode) {
      return _localDb!.fetchPlayerDetailedAnalytics(playerId);
    }
    try {
      final myRows = await _client!
          .from('match_participants')
          .select('''
            match_id, side,
            matches!inner(
              id, status, winner_side, team_a_score, team_b_score,
              match_participants(player_id, side, players(full_name, nickname))
            )
          ''')
          .eq('player_id', playerId)
          .eq('matches.status', 'completed');

      var totalDiff = 0;
      var countedDiff = 0;
      final partnerStats = <String, ({String name, int matches, int wins})>{};
      final opponentStats = <String, ({String name, int matches, int wins})>{};

      for (final row in myRows) {
        final m = row['matches'] as Map<String, dynamic>;
        final mySide = row['side'] as String;
        final winnerSide = m['winner_side'] as String?;
        if (winnerSide == null) continue;
        final won = mySide == winnerSide;

        final scoreA = (m['team_a_score'] as num?)?.toInt() ?? 0;
        final scoreB = (m['team_b_score'] as num?)?.toInt() ?? 0;
        totalDiff += mySide == 'A' ? (scoreA - scoreB) : (scoreB - scoreA);
        countedDiff++;

        final participants = (m['match_participants'] as List<dynamic>?) ?? [];
        for (final p in participants) {
          final pMap = p as Map<String, dynamic>;
          final otherId = pMap['player_id'] as String;
          if (otherId == playerId) continue;
          final otherSide = pMap['side'] as String;
          final pInfo = pMap['players'] as Map<String, dynamic>?;
          final name = (pInfo?['nickname'] as String?)?.trim().isNotEmpty == true
              ? (pInfo!['nickname'] as String).trim()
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
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
