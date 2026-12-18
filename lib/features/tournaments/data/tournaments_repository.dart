import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/tournament_generator.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/tournaments/domain/tournament_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final tournamentsRepositoryProvider = Provider<TournamentsRepository>((ref) {
  final isLocal = ref.watch(localModeProvider).value ?? false;
  return TournamentsRepository(
    ref.watch(supabaseClientProvider),
    localDb: ref.watch(localDatabaseProvider),
    useLocalMode: isLocal,
  );
});

class TournamentsRepository {
  TournamentsRepository(
    this._client, {
    LocalDatabaseService? localDb,
    this.useLocalMode = false,
  }) : _localDb = localDb;

  final SupabaseClient? _client;
  final LocalDatabaseService? _localDb;
  final bool useLocalMode;
  final _generator = const TournamentGenerator();

  Future<List<TournamentSummary>> fetchTournaments() async {
    if (useLocalMode) {
      return _localDb!.fetchTournaments();
    }
    try {
      final rows = await _client!
          .from('tournaments')
          .select()
          .order('created_at', ascending: false);
      return rows.map(TournamentSummary.fromJson).toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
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
    if (useLocalMode) {
      return _localDb!.createTournament(
        name: name,
        format: format,
        matchFormat: matchFormat,
        seedingMode: seedingMode,
        hasThirdPlace: hasThirdPlace,
        isRanked: isRanked,
        targetScore: targetScore,
        winByTwo: winByTwo,
        teamPlayersList: teamPlayersList,
      );
    }
    try {
      final tRow = await _client!
          .from('tournaments')
          .insert({
            'name': name.trim(),
            'format': format,
            'match_format': matchFormat,
            'seeding_mode': seedingMode,
            'status': 'in_progress',
            'has_third_place': hasThirdPlace,
            'is_ranked': isRanked,
            'target_score': targetScore,
            'win_by_two': winByTwo,
          })
          .select()
          .single();

      final tournamentId = tRow['id'] as String;
      final competitors = <TournamentCompetitor>[];

      for (final group in teamPlayersList) {
        final teamName = group.map((p) => p.shortName).join(' & ');
        final teamRow = await _client
            .from('teams')
            .insert({
              'tournament_id': tournamentId,
              'name': teamName,
            })
            .select()
            .single();
        final teamId = teamRow['id'] as String;

        await _client.from('team_members').insert(
              group
                  .map((p) => {'team_id': teamId, 'player_id': p.id})
                  .toList(),
            );

        final avgRating = group.fold<int>(
                0, (s, p) => s + p.ratingFor(matchFormat)) /
            group.length;

        competitors.add(TournamentCompetitor(
          teamId: teamId,
          name: teamName,
          playerIds: group.map((p) => p.id).toList(),
          averageRating: avgRating,
        ));
      }

      final seeded = _generator.seedCompetitors(
        competitors,
        seedingMode: seedingMode,
      );

      for (var i = 0; i < seeded.length; i++) {
        await _client.from('tournament_entries').insert({
          'tournament_id': tournamentId,
          'team_id': seeded[i].teamId,
          'seed': i + 1,
        });
      }

      if (format == 'single_elimination' || format == 'double_elimination') {
        final nodes = format == 'double_elimination'
            ? _generator.generateDoubleElimination(seeded)
            : _generator.generateSingleElimination(
                seeded,
                hasThirdPlace: hasThirdPlace,
              );

        // Insert from final round backwards so next_bracket_entry_id is known
        final maxRound =
            nodes.map((n) => n.roundNumber).reduce((a, b) => a > b ? a : b);
        final idByKey = <String, String>{};

        for (var r = maxRound; r >= 1; r--) {
          final roundNodes = nodes.where((n) => n.roundNumber == r);
          for (final n in roundNodes) {
            final nextId = n.nextRoundNumber != null
                ? idByKey['${n.nextRoundNumber}_${n.nextMatchIndex}_false']
                : null;

            final inserted = await _client
                .from('bracket_entries')
                .insert({
                  'tournament_id': tournamentId,
                  'round_number': n.roundNumber,
                  'match_index': n.matchIndex,
                  'is_third_place': n.isThirdPlace,
                  'team_a_id': n.teamAId,
                  'team_b_id': n.teamBId,
                  'winner_team_id': n.winnerTeamId,
                  'is_bye': n.isBye,
                  'next_bracket_entry_id': nextId,
                  'next_slot': n.nextSlot,
                })
                .select()
                .single();

            idByKey['${n.roundNumber}_${n.matchIndex}_${n.isThirdPlace}'] =
                inserted['id'] as String;
          }
        }
      } else if (format == 'round_robin') {
        final pairings = _generator.generateRoundRobin(seeded);
        for (var i = 0; i < pairings.length; i++) {
          final p = pairings[i];
          await _client.from('bracket_entries').insert({
            'tournament_id': tournamentId,
            'round_number': p.roundNumber,
            'match_index': i,
            'is_third_place': false,
            'team_a_id': p.teamAId,
            'team_b_id': p.teamBId,
            'is_bye': false,
          });
        }
      }

      return tournamentId;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<TournamentDetailData> fetchTournamentDetail(String tournamentId) async {
    if (useLocalMode) {
      return _localDb!.fetchTournamentDetail(tournamentId);
    }
    try {
      final tRow = await _client!
          .from('tournaments')
          .select()
          .eq('id', tournamentId)
          .single();

      final teamRows = await _client
          .from('teams')
          .select('id, name, team_members(player_id), tournament_entries(seed)')
          .eq('tournament_id', tournamentId);

      final teams = <String, TournamentTeam>{};
      for (final row in teamRows) {
        final id = row['id'] as String;
        final members = (row['team_members'] as List<dynamic>? ?? [])
            .map((e) => (e as Map<String, dynamic>)['player_id'] as String)
            .toList();
        final entries = row['tournament_entries'] as List<dynamic>? ?? [];
        final seed = entries.isNotEmpty
            ? ((entries.first as Map<String, dynamic>)['seed'] as num?)?.toInt()
            : null;
        teams[id] = TournamentTeam(
          id: id,
          name: row['name'] as String,
          playerIds: members,
          seed: seed,
        );
      }

      final beRows = await _client
          .from('bracket_entries')
          .select('*, matches(team_a_score, team_b_score, status)')
          .eq('tournament_id', tournamentId)
          .order('round_number', ascending: true)
          .order('match_index', ascending: true);

      return TournamentDetailData(
        tournament: TournamentSummary.fromJson(tRow),
        teams: teams,
        bracketEntries: beRows.map(BracketEntryNode.fromJson).toList(),
      );
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  /// Creates the underlying `matches` row for a bracket node if not yet created.
  Future<String> ensureMatchForBracketNode({
    required TournamentSummary tournament,
    required BracketEntryNode node,
    required TournamentTeam teamA,
    required TournamentTeam teamB,
  }) async {
    if (node.matchId != null) return node.matchId!;
    if (useLocalMode) {
      return _localDb!.ensureMatchForBracketNode(
        tournament: tournament,
        node: node,
        teamA: teamA,
        teamB: teamB,
      );
    }
    try {
      final mRow = await _client!
          .from('matches')
          .insert({
            'tournament_id': tournament.id,
            'format': tournament.matchFormat,
            'is_ranked': tournament.isRanked,
            'status': 'in_progress',
            'target_score': tournament.targetScore,
            'win_by_two': tournament.winByTwo,
            'score_cap': tournament.scoreCap,
            'best_of': tournament.bestOf,
            'started_at': DateTime.now().toUtc().toIso8601String(),
          })
          .select()
          .single();

      final matchId = mRow['id'] as String;

      final participants = <Map<String, dynamic>>[];
      for (var i = 0; i < teamA.playerIds.length; i++) {
        participants.add({
          'match_id': matchId,
          'player_id': teamA.playerIds[i],
          'side': 'A',
          'slot': i + 1,
        });
      }
      for (var i = 0; i < teamB.playerIds.length; i++) {
        participants.add({
          'match_id': matchId,
          'player_id': teamB.playerIds[i],
          'side': 'B',
          'slot': i + 1,
        });
      }
      await _client.from('match_participants').insert(participants);

      await _client
          .from('bracket_entries')
          .update({'match_id': matchId})
          .eq('id', node.id);

      return matchId;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
