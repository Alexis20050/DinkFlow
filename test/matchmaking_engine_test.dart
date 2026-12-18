import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

PlayingSession _session({
  String format = 'doubles',
  SessionCategory category = SessionCategory.open,
  MatchmakingMode mode = MatchmakingMode.rotatingDoubles,
}) =>
    PlayingSession(
      id: 's1',
      name: 'Test Session',
      status: 'active',
      format: format,
      category: category,
      isRanked: false,
      matchmakingMode: mode,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      startedAt: DateTime.utc(2026, 1, 1),
    );

List<Court> _courts(int count, {Set<int> unavailable = const {}}) =>
    List.generate(
      count,
      (i) => Court(
        id: 'c${i + 1}',
        sessionId: 's1',
        courtNumber: i + 1,
        name: 'Court ${i + 1}',
        status: unavailable.contains(i + 1)
            ? CourtStatus.unavailable
            : CourtStatus.available,
      ),
    );

List<SessionPlayer> _players(
  int count, {
  List<int>? ratings,
  Set<int> resting = const {},
  Set<int> left = const {},
  List<int>? gamesPlayed,
}) =>
    List.generate(
      count,
      (i) {
        final idx = i + 1;
        final rating = ratings != null && i < ratings.length ? ratings[i] : 1200;
        final status = left.contains(idx)
            ? SessionAttendanceStatus.leftSession
            : resting.contains(idx)
                ? SessionAttendanceStatus.resting
                : SessionAttendanceStatus.available;
        return SessionPlayer(
          id: 'sp$idx',
          sessionId: 's1',
          playerId: 'p$idx',
          player: Player(
            id: 'p$idx',
            fullName: 'Player $idx',
            initialSkillLevel: SkillLevel.intermediate,
            isArchived: false,
            registeredAt: DateTime.utc(2026, 1, 1),
            doublesRating: rating,
            singlesRating: rating,
          ),
          status: status,
          waitingSince: DateTime.utc(2026, 1, 1, 8, i),
          gamesPlayed:
              gamesPlayed != null && i < gamesPlayed.length ? gamesPlayed[i] : 0,
          consecutiveGames: 0,
        );
      },
    );

void main() {
  const engine = MatchmakingEngine();

  group('MatchmakingEngine mandatory scenarios', () {
    test('4 players and 1 doubles court', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(1),
        sessionPlayers: _players(4),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 1);
      expect(res.waitingQueue, isEmpty);
    });

    test('8 players and 2 doubles courts', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2),
        sessionPlayers: _players(8),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 2);
      expect(res.waitingQueue, isEmpty);
      final assignedIds = res.proposals
          .expand((p) => [...p.teamA, ...p.teamB])
          .map((e) => e.playerId)
          .toSet();
      expect(assignedIds.length, 8);
    });

    test('10 players and 2 doubles courts leaves 2 waiting', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2),
        sessionPlayers: _players(10),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 2);
      expect(res.waitingQueue.length, 2);
    });

    test('24 players and 4 doubles courts assigns 16 and queues 8', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(4),
        sessionPlayers: _players(24),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 4);
      expect(res.waitingQueue.length, 8);
    });

    test('More courts than eligible players', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(5),
        sessionPlayers: _players(4),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 1);
    });

    test('Insufficient players returns 0 proposals and warning', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2),
        sessionPlayers: _players(3),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals, isEmpty);
      expect(res.warning, isNotNull);
    });

    test('Odd player counts (7 players, 2 courts) assigns 1 match and queues 3', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2),
        sessionPlayers: _players(7),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 1);
      expect(res.waitingQueue.length, 3);
    });

    test('All players resting returns 0 proposals', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2),
        sessionPlayers: _players(8, resting: {1, 2, 3, 4, 5, 6, 7, 8}),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals, isEmpty);
    });

    test('Excludes resting, left_session, and unavailable courts', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(2, unavailable: {1}),
        sessionPlayers: _players(6, resting: {1}, left: {2}),
        sessionMatches: const [],
        seed: 42,
      );
      expect(res.proposals.length, 1);
      final ids = res.proposals.first.teamA
          .followedBy(res.proposals.first.teamB)
          .map((e) => e.playerId)
          .toSet();
      expect(ids.contains('p1'), isFalse);
      expect(ids.contains('p2'), isFalse);
    });

    test('Prioritizes players with fewer games played', () {
      final res = engine.generate(
        session: _session(),
        courts: _courts(1),
        sessionPlayers: _players(6, gamesPlayed: [3, 3, 0, 0, 0, 0]),
        sessionMatches: const [],
        seed: 42,
      );
      final ids = res.proposals.first.teamA
          .followedBy(res.proposals.first.teamB)
          .map((e) => e.playerId)
          .toSet();
      expect(ids, containsAll(['p3', 'p4', 'p5', 'p6']));
    });

    test('Balanced matchmaking minimizes team rating difference', () {
      // Ratings: 1600, 1500, 1100, 1000 -> Optimal balanced is (1600+1000)=1300 vs (1500+1100)=1300 (diff 0)
      final res = engine.generate(
        session: _session(mode: MatchmakingMode.balanced),
        courts: _courts(1),
        sessionPlayers: _players(4, ratings: [1600, 1500, 1100, 1000]),
        sessionMatches: const [],
        seed: 1,
      );
      expect(res.proposals.length, 1);
      expect(res.proposals.first.ratingDiff, 0.0);
    });

    test('Rotating doubles avoids repeated partners from prior match', () {
      final players = _players(4);
      final priorMatch = MatchRecord(
        id: 'm1',
        format: 'doubles',
        isRanked: true,
        status: 'completed',
        winnerSide: 'A',
        targetScore: 11,
        winByTwo: true,
        bestOf: 1,
        teamAScore: 11,
        teamBScore: 8,
        teamAPlayers: [players[0].player, players[1].player],
        teamBPlayers: [players[2].player, players[3].player],
      );

      final res = engine.generate(
        session: _session(mode: MatchmakingMode.rotatingDoubles),
        courts: _courts(1),
        sessionPlayers: players,
        sessionMatches: [priorMatch],
        seed: 7,
      );
      final teamAIds = res.proposals.first.teamA.map((e) => e.playerId).toSet();
      expect(teamAIds.containsAll(['p1', 'p2']), isFalse);
      expect(teamAIds.containsAll(['p3', 'p4']), isFalse);
    });

    test('Manual assignment rejects duplicate players and active players', () {
      final players = _players(4);
      final court = _courts(1).first;
      final dupErr = engine.validateManualAssignment(
        format: 'doubles',
        court: court,
        teamA: [players[0], players[1]],
        teamB: [players[1], players[2]],
        activeMatches: const [],
      );
      expect(dupErr, isNotNull);

      final activeMatch = MatchRecord(
        id: 'm_active',
        format: 'doubles',
        isRanked: true,
        status: 'in_progress',
        targetScore: 11,
        winByTwo: true,
        bestOf: 1,
        teamAScore: 0,
        teamBScore: 0,
        teamAPlayers: [players[0].player],
        teamBPlayers: [players[2].player],
      );
      final activeErr = engine.validateManualAssignment(
        format: 'doubles',
        court: court,
        teamA: [players[0], players[1]],
        teamB: [players[2], players[3]],
        activeMatches: [activeMatch],
      );
      expect(activeErr, isNotNull);
    });

    test('Mixed doubles pairs 1 Male + 1 Female on each team', () {
      final mixedPlayers = [
        SessionPlayer(
          id: 'sp1',
          sessionId: 's1',
          playerId: 'm1',
          player: Player(
            id: 'm1',
            fullName: 'Male 1',
            gender: PlayerGender.male,
            isArchived: false,
            registeredAt: DateTime.utc(2026, 1, 1),
          ),
          status: SessionAttendanceStatus.available,
          waitingSince: DateTime.utc(2026, 1, 1),
          gamesPlayed: 0,
          consecutiveGames: 0,
        ),
        SessionPlayer(
          id: 'sp2',
          sessionId: 's1',
          playerId: 'm2',
          player: Player(
            id: 'm2',
            fullName: 'Male 2',
            gender: PlayerGender.male,
            isArchived: false,
            registeredAt: DateTime.utc(2026, 1, 1),
          ),
          status: SessionAttendanceStatus.available,
          waitingSince: DateTime.utc(2026, 1, 1),
          gamesPlayed: 0,
          consecutiveGames: 0,
        ),
        SessionPlayer(
          id: 'sp3',
          sessionId: 's1',
          playerId: 'f1',
          player: Player(
            id: 'f1',
            fullName: 'Female 1',
            gender: PlayerGender.female,
            isArchived: false,
            registeredAt: DateTime.utc(2026, 1, 1),
          ),
          status: SessionAttendanceStatus.available,
          waitingSince: DateTime.utc(2026, 1, 1),
          gamesPlayed: 0,
          consecutiveGames: 0,
        ),
        SessionPlayer(
          id: 'sp4',
          sessionId: 's1',
          playerId: 'f2',
          player: Player(
            id: 'f2',
            fullName: 'Female 2',
            gender: PlayerGender.female,
            isArchived: false,
            registeredAt: DateTime.utc(2026, 1, 1),
          ),
          status: SessionAttendanceStatus.available,
          waitingSince: DateTime.utc(2026, 1, 1),
          gamesPlayed: 0,
          consecutiveGames: 0,
        ),
      ];

      final res = engine.generate(
        session: _session(category: SessionCategory.mixed),
        courts: _courts(1),
        sessionPlayers: mixedPlayers,
        sessionMatches: const [],
        seed: 1,
      );

      expect(res.proposals.length, 1);
      final p = res.proposals.first;
      expect(
        p.teamA.where((e) => e.player.gender == PlayerGender.male).length,
        1,
      );
      expect(
        p.teamA.where((e) => e.player.gender == PlayerGender.female).length,
        1,
      );
      expect(
        p.teamB.where((e) => e.player.gender == PlayerGender.male).length,
        1,
      );
      expect(
        p.teamB.where((e) => e.player.gender == PlayerGender.female).length,
        1,
      );
    });

    test('Paddle Stack (FIFO) selects first 4 waiting players in queue order', () {
      final res = engine.generate(
        session: _session(mode: MatchmakingMode.paddleStack),
        courts: _courts(1),
        sessionPlayers: _players(6, gamesPlayed: [3, 2, 1, 0, 0, 0]),
        sessionMatches: const [],
      );
      expect(res.proposals.length, 1);
      final assignedIds = [
        ...res.proposals.first.teamA.map((e) => e.playerId),
        ...res.proposals.first.teamB.map((e) => e.playerId),
      ];
      expect(assignedIds, ['p1', 'p2', 'p3', 'p4']);
      expect(res.waitingQueue.map((e) => e.playerId).toList(), ['p5', 'p6']);
    });

    test('Winners Stay & Split keeps winners on opposite teams against challengers', () {
      final players = _players(6);
      final prevMatch = MatchRecord(
        id: 'm1',
        sessionId: 's1',
        courtId: 'c1',
        format: 'doubles',
        isRanked: false,
        status: 'completed',
        winnerSide: 'A',
        targetScore: 11,
        winByTwo: true,
        bestOf: 1,
        teamAScore: 11,
        teamBScore: 7,
        completedAt: DateTime.utc(2026, 1, 1, 9, 0),
        teamAPlayers: [players[0].player, players[1].player],
        teamBPlayers: [players[2].player, players[3].player],
      );
      final res = engine.generate(
        session: _session(mode: MatchmakingMode.winnersStay),
        courts: _courts(1),
        sessionPlayers: players,
        sessionMatches: [prevMatch],
      );
      expect(res.proposals.length, 1);
      final p = res.proposals.first;
      // Winners p1 and p2 are split across Team A and Team B
      expect(p.teamA.any((e) => e.playerId == 'p1'), isTrue);
      expect(p.teamB.any((e) => e.playerId == 'p2'), isTrue);
    });

    test('Winners Stay & Split rotates winners out after maxConsecutiveWins', () {
      final players = _players(6);
      final matches = [
        MatchRecord(
          id: 'm1',
          sessionId: 's1',
          courtId: 'c1',
          format: 'doubles',
          isRanked: false,
          status: 'completed',
          winnerSide: 'A',
          targetScore: 11,
          winByTwo: true,
          bestOf: 1,
          teamAScore: 11,
          teamBScore: 6,
          completedAt: DateTime.utc(2026, 1, 1, 9, 0),
          teamAPlayers: [players[0].player, players[1].player],
          teamBPlayers: [players[2].player, players[3].player],
        ),
        MatchRecord(
          id: 'm2',
          sessionId: 's1',
          courtId: 'c1',
          format: 'doubles',
          isRanked: false,
          status: 'completed',
          winnerSide: 'A',
          targetScore: 11,
          winByTwo: true,
          bestOf: 1,
          teamAScore: 11,
          teamBScore: 8,
          completedAt: DateTime.utc(2026, 1, 1, 9, 20),
          teamAPlayers: [players[0].player, players[1].player],
          teamBPlayers: [players[4].player, players[5].player],
        ),
      ];
      final res = engine.generate(
        session: _session(mode: MatchmakingMode.winnersStay),
        courts: _courts(1),
        sessionPlayers: players,
        sessionMatches: matches,
        maxConsecutiveWins: 2,
      );
      expect(res.proposals.length, 1);
      final assignedIds = [
        ...res.proposals.first.teamA.map((e) => e.playerId),
        ...res.proposals.first.teamB.map((e) => e.playerId),
      ];
      // p1 and p2 hit 2-win cap, so they rotate off — fresh 4 come from queue order
      expect(assignedIds.contains('p3'), isTrue);
      expect(assignedIds.contains('p4'), isTrue);
    });

    test('previewUpNext returns next 4 players for doubles', () {
      final upNext = engine.previewUpNext(
        session: _session(mode: MatchmakingMode.paddleStack),
        sessionPlayers: _players(6),
        sessionMatches: const [],
      );
      expect(upNext.map((e) => e.playerId).toList(), ['p1', 'p2', 'p3', 'p4']);
    });
  });
}
