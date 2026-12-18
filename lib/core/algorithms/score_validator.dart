class GameScoreInput {
  const GameScoreInput({
    required this.gameNumber,
    required this.teamAScore,
    required this.teamBScore,
  });

  final int gameNumber;
  final int teamAScore;
  final int teamBScore;

  Map<String, dynamic> toJson() => {
        'game_number': gameNumber,
        'team_a_score': teamAScore,
        'team_b_score': teamBScore,
      };
}

class ScoreValidator {
  const ScoreValidator._();

  static String? validateSingleGame({
    required int scoreA,
    required int scoreB,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
  }) {
    if (scoreA < 0 || scoreB < 0) {
      return 'Scores cannot be negative.';
    }
    if (scoreA == scoreB) {
      return 'A game cannot end in a tie ($scoreA–$scoreB).';
    }

    final high = scoreA > scoreB ? scoreA : scoreB;
    final low = scoreA > scoreB ? scoreB : scoreA;
    final diff = high - low;

    if (scoreCap != null && high > scoreCap) {
      return 'Score cannot exceed the score cap of $scoreCap.';
    }

    if (high < targetScore) {
      return 'Winning score must reach at least $targetScore.';
    }

    final hitCap = scoreCap != null && high == scoreCap;
    if (winByTwo && !hitCap && diff < 2) {
      return 'Win-by-2 is enabled: winner must lead by at least 2 points${scoreCap != null ? ' (unless reaching cap $scoreCap)' : ''}.';
    }

    if (winByTwo && high > targetScore && !hitCap && diff != 2) {
      return 'In win-by-2 overtime above $targetScore, the winning margin must be exactly 2.';
    }

    return null;
  }

  static String? validateMatch({
    required List<GameScoreInput> games,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
    required int bestOf,
  }) {
    if (games.isEmpty) {
      return 'Enter at least one game score.';
    }

    var aWins = 0;
    var bWins = 0;
    for (final g in games) {
      final err = validateSingleGame(
        scoreA: g.teamAScore,
        scoreB: g.teamBScore,
        targetScore: targetScore,
        winByTwo: winByTwo,
        scoreCap: scoreCap,
      );
      if (err != null) {
        return games.length > 1 ? 'Game ${g.gameNumber}: $err' : err;
      }
      if (g.teamAScore > g.teamBScore) {
        aWins++;
      } else {
        bWins++;
      }
    }

    final requiredWins = bestOf == 3 ? 2 : 1;
    if (aWins < requiredWins && bWins < requiredWins) {
      return 'Best-of-$bestOf requires $requiredWins game wins.';
    }
    return null;
  }
}
