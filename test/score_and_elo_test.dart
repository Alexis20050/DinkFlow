import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';

void main() {
  group('ScoreValidator', () {
    test('Accepts valid 11-9 win-by-2', () {
      expect(
        ScoreValidator.validateSingleGame(
          scoreA: 11,
          scoreB: 9,
          targetScore: 11,
          winByTwo: true,
        ),
        isNull,
      );
    });

    test('Rejects 11-10 when win-by-2 is enabled and no cap', () {
      expect(
        ScoreValidator.validateSingleGame(
          scoreA: 11,
          scoreB: 10,
          targetScore: 11,
          winByTwo: true,
        ),
        isNotNull,
      );
    });

    test('Accepts 15-14 when score cap is 15', () {
      expect(
        ScoreValidator.validateSingleGame(
          scoreA: 15,
          scoreB: 14,
          targetScore: 11,
          winByTwo: true,
          scoreCap: 15,
        ),
        isNull,
      );
    });

    test('Rejects tie games and scores below target', () {
      expect(
        ScoreValidator.validateSingleGame(
          scoreA: 11,
          scoreB: 11,
          targetScore: 11,
          winByTwo: false,
        ),
        isNotNull,
      );
      expect(
        ScoreValidator.validateSingleGame(
          scoreA: 9,
          scoreB: 5,
          targetScore: 11,
          winByTwo: true,
        ),
        isNotNull,
      );
    });

    test('Validates best-of-3 match requires 2 wins', () {
      expect(
        ScoreValidator.validateMatch(
          games: const [
            GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 8),
          ],
          targetScore: 11,
          winByTwo: true,
          bestOf: 3,
        ),
        isNotNull,
      );
      expect(
        ScoreValidator.validateMatch(
          games: const [
            GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 8),
            GameScoreInput(gameNumber: 2, teamAScore: 11, teamBScore: 6),
          ],
          targetScore: 11,
          winByTwo: true,
          bestOf: 3,
        ),
        isNull,
      );
    });
  });

  group('RankTierInfo', () {
    test('Unranked during placement (<5 ranked matches)', () {
      final tier = RankTierInfo.forPlayer(rating: 1450, rankedMatchesPlayed: 4);
      expect(tier.name, 'Unranked');
      expect(tier.isPlacement, isTrue);
    });

    test('Correct tier thresholds after placement', () {
      expect(RankTierInfo.forPlayer(rating: 1050, rankedMatchesPlayed: 5).name, 'Bronze');
      expect(RankTierInfo.forPlayer(rating: 1200, rankedMatchesPlayed: 5).name, 'Silver');
      expect(RankTierInfo.forPlayer(rating: 1350, rankedMatchesPlayed: 5).name, 'Gold');
      expect(RankTierInfo.forPlayer(rating: 1550, rankedMatchesPlayed: 5).name, 'Platinum');
      expect(RankTierInfo.forPlayer(rating: 1750, rankedMatchesPlayed: 5).name, 'Diamond');
      expect(RankTierInfo.forPlayer(rating: 1950, rankedMatchesPlayed: 5).name, 'Master');
      expect(RankTierInfo.forPlayer(rating: 2150, rankedMatchesPlayed: 5).name, 'Grandmaster');
    });
  });
}
