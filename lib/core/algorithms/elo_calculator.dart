import 'dart:math';

import 'package:sheeshaball/core/constants/app_constants.dart';

class EloPlayerState {
  const EloPlayerState({
    required this.rating,
    required this.highestRating,
    required this.rankedMatchesPlayed,
  });

  final int rating;
  final int highestRating;
  final int rankedMatchesPlayed;

  EloPlayerState copyWith({
    int? rating,
    int? highestRating,
    int? rankedMatchesPlayed,
  }) {
    return EloPlayerState(
      rating: rating ?? this.rating,
      highestRating: highestRating ?? this.highestRating,
      rankedMatchesPlayed: rankedMatchesPlayed ?? this.rankedMatchesPlayed,
    );
  }
}

class EloMatchRecord {
  const EloMatchRecord({
    required this.matchId,
    required this.format,
    required this.isRanked,
    required this.status,
    required this.winnerSide,
    required this.teamAPlayerIds,
    required this.teamBPlayerIds,
    required this.completedAt,
  });

  final String matchId;
  final String format; // singles | doubles
  final bool isRanked;
  final String status; // completed | walkover | forfeit | cancelled
  final String? winnerSide; // A | B
  final List<String> teamAPlayerIds;
  final List<String> teamBPlayerIds;
  final DateTime completedAt;
}

class EloUpdateResult {
  const EloUpdateResult({
    required this.playerStates,
    required this.ratingDeltasByMatch,
  });

  final Map<String, EloPlayerState> playerStates;
  final Map<String, Map<String, int>> ratingDeltasByMatch;
}

/// Deterministic Elo calculator matching Sheeshaball's ranking rules:
/// - Starting MMR: 1200 per format (`singles` and `doubles` tracked separately)
/// - Placement period: 5 completed ranked matches (`K = 64` provisional, `K = 32` standard)
/// - Doubles uses team average rating for expected score, applying each player's own K-factor
/// - Casual matches and non-completed matches (e.g. walkover/forfeit/bye) do not affect Elo
class EloCalculator {
  const EloCalculator({
    this.startingRating = AppConstants.defaultStartingRating,
    this.placementMatches = AppConstants.defaultPlacementMatches,
    this.provisionalK = AppConstants.defaultProvisionalK,
    this.standardK = AppConstants.defaultStandardK,
  });

  final int startingRating;
  final int placementMatches;
  final int provisionalK;
  final int standardK;

  double expectedScore({
    required double teamRating,
    required double opponentRating,
  }) {
    return 1.0 / (1.0 + pow(10.0, (opponentRating - teamRating) / 400.0));
  }

  int kFactorFor(int rankedMatchesPlayed) {
    return rankedMatchesPlayed < placementMatches ? provisionalK : standardK;
  }

  /// Replays all completed ranked matches of [format] in chronological order
  /// so score corrections always recalculate downstream ratings accurately.
  EloUpdateResult recalculateAll({
    required Iterable<String> playerIds,
    required List<EloMatchRecord> matches,
    required String format,
    Map<String, int>? initialRatings,
  }) {
    final states = <String, EloPlayerState>{};
    for (final pid in playerIds) {
      final start = initialRatings?[pid] ?? startingRating;
      states[pid] = EloPlayerState(
        rating: start,
        highestRating: start,
        rankedMatchesPlayed: 0,
      );
    }

    final relevant = matches
        .where((m) =>
            m.format == format &&
            m.isRanked &&
            m.status == 'completed' &&
            (m.winnerSide == 'A' || m.winnerSide == 'B') &&
            m.teamAPlayerIds.isNotEmpty &&
            m.teamBPlayerIds.isNotEmpty)
        .toList()
      ..sort((a, b) {
        final cmp = a.completedAt.compareTo(b.completedAt);
        return cmp != 0 ? cmp : a.matchId.compareTo(b.matchId);
      });

    final deltasByMatch = <String, Map<String, int>>{};

    for (final m in relevant) {
      // Ensure all participants exist in state map
      for (final pid in [...m.teamAPlayerIds, ...m.teamBPlayerIds]) {
        states.putIfAbsent(
          pid,
          () => EloPlayerState(
            rating: startingRating,
            highestRating: startingRating,
            rankedMatchesPlayed: 0,
          ),
        );
      }

      final teamAAvg = m.teamAPlayerIds
              .fold<int>(0, (sum, id) => sum + states[id]!.rating) /
          m.teamAPlayerIds.length;
      final teamBAvg = m.teamBPlayerIds
              .fold<int>(0, (sum, id) => sum + states[id]!.rating) /
          m.teamBPlayerIds.length;

      final expectedA =
          expectedScore(teamRating: teamAAvg, opponentRating: teamBAvg);
      final expectedB = 1.0 - expectedA;

      final scoreA = m.winnerSide == 'A' ? 1.0 : 0.0;
      final scoreB = 1.0 - scoreA;

      final matchDeltas = <String, int>{};

      for (final pid in m.teamAPlayerIds) {
        final prev = states[pid]!;
        final k = kFactorFor(prev.rankedMatchesPlayed);
        final delta = (k * (scoreA - expectedA)).round();
        final nextRating = max(100, prev.rating + delta);
        matchDeltas[pid] = nextRating - prev.rating;
        states[pid] = EloPlayerState(
          rating: nextRating,
          highestRating: max(prev.highestRating, nextRating),
          rankedMatchesPlayed: prev.rankedMatchesPlayed + 1,
        );
      }

      for (final pid in m.teamBPlayerIds) {
        final prev = states[pid]!;
        final k = kFactorFor(prev.rankedMatchesPlayed);
        final delta = (k * (scoreB - expectedB)).round();
        final nextRating = max(100, prev.rating + delta);
        matchDeltas[pid] = nextRating - prev.rating;
        states[pid] = EloPlayerState(
          rating: nextRating,
          highestRating: max(prev.highestRating, nextRating),
          rankedMatchesPlayed: prev.rankedMatchesPlayed + 1,
        );
      }

      deltasByMatch[m.matchId] = matchDeltas;
    }

    return EloUpdateResult(
      playerStates: states,
      ratingDeltasByMatch: deltasByMatch,
    );
  }
}
