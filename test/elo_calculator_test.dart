import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/elo_calculator.dart';

void main() {
  const calc = EloCalculator();

  group('EloCalculator', () {
    test('Uses provisional K=64 during placement and K=32 after 5 matches', () {
      expect(calc.kFactorFor(0), 64);
      expect(calc.kFactorFor(4), 64);
      expect(calc.kFactorFor(5), 32);
    });

    test('Updates singles ratings for ranked completed match and ignores casual', () {
      final result = calc.recalculateAll(
        playerIds: ['p1', 'p2'],
        format: 'singles',
        matches: [
          EloMatchRecord(
            matchId: 'm1',
            format: 'singles',
            isRanked: true,
            status: 'completed',
            winnerSide: 'A',
            teamAPlayerIds: ['p1'],
            teamBPlayerIds: ['p2'],
            completedAt: DateTime.utc(2026, 1, 1, 10),
          ),
          EloMatchRecord(
            matchId: 'm2',
            format: 'singles',
            isRanked: false, // casual
            status: 'completed',
            winnerSide: 'B',
            teamAPlayerIds: ['p1'],
            teamBPlayerIds: ['p2'],
            completedAt: DateTime.utc(2026, 1, 1, 11),
          ),
        ],
      );

      expect(result.playerStates['p1']!.rating, 1232);
      expect(result.playerStates['p2']!.rating, 1168);
      expect(result.playerStates['p1']!.rankedMatchesPlayed, 1);
      expect(result.playerStates['p1']!.highestRating, 1232);
    });

    test('Doubles uses team average rating and updates all 4 players', () {
      final result = calc.recalculateAll(
        playerIds: ['p1', 'p2', 'p3', 'p4'],
        format: 'doubles',
        matches: [
          EloMatchRecord(
            matchId: 'm1',
            format: 'doubles',
            isRanked: true,
            status: 'completed',
            winnerSide: 'A',
            teamAPlayerIds: ['p1', 'p2'],
            teamBPlayerIds: ['p3', 'p4'],
            completedAt: DateTime.utc(2026, 1, 1, 10),
          ),
        ],
      );

      expect(result.playerStates['p1']!.rating, 1232);
      expect(result.playerStates['p2']!.rating, 1232);
      expect(result.playerStates['p3']!.rating, 1168);
      expect(result.playerStates['p4']!.rating, 1168);
    });

    test('Excludes walkover matches from Elo calculations', () {
      final result = calc.recalculateAll(
        playerIds: ['p1', 'p2'],
        format: 'singles',
        matches: [
          EloMatchRecord(
            matchId: 'm1',
            format: 'singles',
            isRanked: true,
            status: 'walkover',
            winnerSide: 'A',
            teamAPlayerIds: ['p1'],
            teamBPlayerIds: ['p2'],
            completedAt: DateTime.utc(2026, 1, 1, 10),
          ),
        ],
      );
      expect(result.playerStates['p1']!.rating, 1200);
      expect(result.playerStates['p1']!.rankedMatchesPlayed, 0);
    });
  });
}
