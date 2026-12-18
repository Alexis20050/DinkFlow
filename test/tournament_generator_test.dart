import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/tournament_generator.dart';
import 'package:sheeshaball/core/services/export_service.dart';
import 'package:sheeshaball/features/players/domain/player.dart';

List<TournamentCompetitor> _teams(int count) => List.generate(
      count,
      (i) => TournamentCompetitor(
        teamId: 't${i + 1}',
        name: 'Team ${i + 1}',
        playerIds: ['p${i + 1}'],
        averageRating: 1500.0 - i * 50,
      ),
    );

void main() {
  const gen = TournamentGenerator();

  group('TournamentGenerator', () {
    test('Single elimination with 5 teams (non-power-of-two) creates 3 Round 1 byes', () {
      final nodes = gen.generateSingleElimination(_teams(5));
      final r1 = nodes.where((n) => n.roundNumber == 1).toList();
      final r2 = nodes.where((n) => n.roundNumber == 2).toList();
      final r3 = nodes.where((n) => n.roundNumber == 3).toList();

      expect(r1.length, 4);
      expect(r1.where((n) => n.isBye).length, 3);
      expect(r2.length, 2);
      expect(r3.length, 1);
      // Top 3 seeds receive byes and advance automatically to Round 2
      expect(r2.where((n) => n.teamAId != null || n.teamBId != null).length, 2);
    });

    test('Round robin with 5 teams produces 10 unique pairings', () {
      final pairings = gen.generateRoundRobin(_teams(5));
      expect(pairings.length, 10);
      final uniquePairs = pairings
          .map((p) => p.teamAId.compareTo(p.teamBId) <= 0
              ? '${p.teamAId}|${p.teamBId}'
              : '${p.teamBId}|${p.teamAId}')
          .toSet();
      expect(uniquePairs.length, 10);
    });

    test('Round robin tie-breaker prioritizes wins, then H2H, then point diff', () {
      final standings = gen.sortRoundRobinStandings(
        const [
          RoundRobinStanding(
            teamId: 't1',
            name: 'T1',
            wins: 2,
            losses: 1,
            pointsFor: 30,
            pointsAgainst: 20,
          ),
          RoundRobinStanding(
            teamId: 't2',
            name: 'T2',
            wins: 2,
            losses: 1,
            pointsFor: 35,
            pointsAgainst: 20,
          ),
        ],
        headToHeadWinnerByPair: const {'t1|t2': 't1'},
      );
      expect(standings.first.teamId, 't1');
    });

    test('King of the Court rotates losers to queue and keeps winner on court', () {
      final initial = KingOfCourtState.initial(
        teamIds: ['t1', 't2', 't3', 't4'],
        courtCount: 1,
      );
      expect(initial.courtAssignments.first, ('t1', 't2'));
      expect(initial.waitingQueue, ['t3', 't4']);

      final next = initial.recordResult(courtIndex: 0, winnerSide: 'A');
      expect(next.courtAssignments.first, ('t1', 't3'));
      expect(next.waitingQueue, ['t4', 't2']);
      expect(next.winsByTeam['t1'], 1);
    });

    test('Double elimination creates winners, losers, and finals nodes', () {
      final nodes = gen.generateDoubleElimination(_teams(4));
      expect(nodes.any((n) => n.bracketSide == 'winners'), isTrue);
      expect(nodes.any((n) => n.bracketSide == 'losers'), isTrue);
      expect(nodes.where((n) => n.bracketSide == 'finals').length, 1);
    });

    test('Rotating-partner round robin creates mixer rounds for 4+ players', () {
      final matches = gen.generateRotatingPartnerRoundRobin(_teams(4));
      expect(matches.length, 3);
      for (final m in matches) {
        expect(m.teamAPlayerIds.length, 2);
        expect(m.teamBPlayerIds.length, 2);
      }
    });
  });

  group('ExportService', () {
    test('CSV export escapes commas and contains no secrets', () {
      final csv = ExportService.buildPlayersCsv([
        Player(
          id: 'p1',
          fullName: 'Dela Cruz, Juan',
          initialSkillLevel: SkillLevel.intermediate,
          isArchived: false,
          registeredAt: DateTime.utc(2026, 1, 1),
        ),
      ]);
      expect(csv, contains('"Dela Cruz, Juan"'));
      expect(csv, isNot(contains('sb_secret')));
    });
  });
}
