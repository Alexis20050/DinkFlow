import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

SessionPlayer _makePlayer(
  String id, {
  int rating = 1200,
  double? skillRating,
  SkillLevel skillLevel = SkillLevel.intermediate,
  int gamesPlayed = 0,
  int gamesOffset = 0,
  int waitMinsAgo = 10,
  DateTime? lastPlayedAt,
  String? partnerGroupId,
}) {
  final now = DateTime.utc(2026, 12, 22, 12, 0);
  return SessionPlayer(
    id: 'sp_$id',
    sessionId: 's1',
    playerId: id,
    player: Player(
      id: id,
      fullName: 'Player $id',
      initialSkillLevel: skillLevel,
      skillRating: skillRating,
      isArchived: false,
      registeredAt: now,
      doublesRating: rating,
      singlesRating: rating,
    ),
    status: SessionAttendanceStatus.available,
    waitingSince: now.subtract(Duration(minutes: waitMinsAgo)),
    lastPlayedAt: lastPlayedAt,
    gamesPlayed: gamesPlayed,
    consecutiveGames: 0,
    gamesOffset: gamesOffset,
    partnerGroupId: partnerGroupId,
  );
}

PlayingSession _makeSession({
  MatchmakingMode mode = MatchmakingMode.rotatingDoubles,
  int restPeriodMinutes = 0,
  int? maxConsecutiveWins = 2,
}) {
  return PlayingSession(
    id: 's1',
    name: 'Test Open Play',
    status: 'active',
    format: 'doubles',
    isRanked: false,
    matchmakingMode: mode,
    partnerMode: 'rotating',
    targetScore: 11,
    winByTwo: true,
    bestOf: 1,
    restPeriodMinutes: restPeriodMinutes,
    maxConsecutiveWins: maxConsecutiveWins,
    startedAt: DateTime.utc(2026, 12, 22, 10, 0),
  );
}

void main() {
  const engine = MatchmakingEngine();
  final now = DateTime.utc(2026, 12, 22, 12, 0);

  test('Late joiner with gamesOffset does not cut ahead of longer-waiting regulars',
      () {
    final regulars = [
      _makePlayer('r1', gamesPlayed: 3, waitMinsAgo: 15),
      _makePlayer('r2', gamesPlayed: 3, waitMinsAgo: 14),
      _makePlayer('r3', gamesPlayed: 3, waitMinsAgo: 13),
      _makePlayer('r4', gamesPlayed: 3, waitMinsAgo: 12),
    ];
    final lateJoiner = _makePlayer(
      'late',
      gamesPlayed: 0,
      gamesOffset: MatchmakingEngine.computeLateJoinerOffset(regulars), // 3
      waitMinsAgo: 1,
    );

    final res = engine.generate(
      session: _makeSession(),
      courts: const [
        Court(
          id: 'c1',
          sessionId: 's1',
          courtNumber: 1,
          name: 'Court 1',
          status: CourtStatus.available,
        ),
      ],
      sessionPlayers: [...regulars, lateJoiner],
      sessionMatches: const [],
      nowUtc: now,
      seed: 1,
    );

    expect(res.proposals, hasLength(1));
    final assignedIds = {
      ...res.proposals.first.teamA.map((e) => e.playerId),
      ...res.proposals.first.teamB.map((e) => e.playerId),
    };
    expect(assignedIds.contains('late'), isFalse);
  });

  test('Per-court skill tiers partition Competitive and Beginner courts cleanly',
      () {
    final comp = [
      _makePlayer('c1', skillRating: 4.2, skillLevel: SkillLevel.advanced),
      _makePlayer('c2', skillRating: 4.1, skillLevel: SkillLevel.advanced),
      _makePlayer('c3', skillRating: 4.0, skillLevel: SkillLevel.advanced),
      _makePlayer('c4', skillRating: 3.9, skillLevel: SkillLevel.advanced),
    ];
    final beg = [
      _makePlayer('b1', skillRating: 2.5, skillLevel: SkillLevel.beginner),
      _makePlayer('b2', skillRating: 2.6, skillLevel: SkillLevel.beginner),
      _makePlayer('b3', skillRating: 2.7, skillLevel: SkillLevel.beginner),
      _makePlayer('b4', skillRating: 2.8, skillLevel: SkillLevel.beginner),
    ];

    final res = engine.generate(
      session: _makeSession(),
      courts: const [
        Court(
          id: 'court_comp',
          sessionId: 's1',
          courtNumber: 1,
          name: 'Court 1',
          status: CourtStatus.available,
          tier: CourtTier.competitive,
        ),
        Court(
          id: 'court_beg',
          sessionId: 's1',
          courtNumber: 2,
          name: 'Court 2',
          status: CourtStatus.available,
          tier: CourtTier.beginner,
        ),
      ],
      sessionPlayers: [...comp, ...beg],
      sessionMatches: const [],
      nowUtc: now,
      seed: 2,
    );

    expect(res.proposals, hasLength(2));
    final pComp = res.proposals.firstWhere((p) => p.court.id == 'court_comp');
    final pBeg = res.proposals.firstWhere((p) => p.court.id == 'court_beg');

    for (final sp in [...pComp.teamA, ...pComp.teamB]) {
      expect(sp.playerId.startsWith('c'), isTrue);
    }
    for (final sp in [...pBeg.teamA, ...pBeg.teamB]) {
      expect(sp.playerId.startsWith('b'), isTrue);
    }
  });

  test('Duo Lock keeps players with same partnerGroupId on the same team', () {
    final players = [
      _makePlayer('d1', rating: 1500, partnerGroupId: 'duoA'),
      _makePlayer('d2', rating: 1500, partnerGroupId: 'duoA'),
      _makePlayer('x1', rating: 1100),
      _makePlayer('x2', rating: 1100),
    ];

    final res = engine.generate(
      session: _makeSession(mode: MatchmakingMode.balanced),
      courts: const [
        Court(
          id: 'c1',
          sessionId: 's1',
          courtNumber: 1,
          name: 'Court 1',
          status: CourtStatus.available,
        ),
      ],
      sessionPlayers: players,
      sessionMatches: const [],
      nowUtc: now,
      seed: 3,
    );

    expect(res.proposals, hasLength(1));
    final teamAIds = res.proposals.first.teamA.map((e) => e.playerId).toSet();
    final teamBIds = res.proposals.first.teamB.map((e) => e.playerId).toSet();
    final togetherOnA = teamAIds.contains('d1') && teamAIds.contains('d2');
    final togetherOnB = teamBIds.contains('d1') && teamBIds.contains('d2');
    expect(togetherOnA || togetherOnB, isTrue);
  });

  test('Rest cooldown skips recently finished players when rested players exist',
      () {
    final rested = [
      _makePlayer('r1', waitMinsAgo: 10),
      _makePlayer('r2', waitMinsAgo: 10),
      _makePlayer('r3', waitMinsAgo: 10),
      _makePlayer('r4', waitMinsAgo: 10),
    ];
    final hot = _makePlayer(
      'hot',
      gamesPlayed: 0,
      lastPlayedAt: now.subtract(const Duration(minutes: 1)),
    );

    final res = engine.generate(
      session: _makeSession(restPeriodMinutes: 5),
      courts: const [
        Court(
          id: 'c1',
          sessionId: 's1',
          courtNumber: 1,
          name: 'Court 1',
          status: CourtStatus.available,
        ),
      ],
      sessionPlayers: [hot, ...rested],
      sessionMatches: const [],
      nowUtc: now,
      seed: 4,
    );

    expect(res.proposals, hasLength(1));
    final assignedIds = {
      ...res.proposals.first.teamA.map((e) => e.playerId),
      ...res.proposals.first.teamB.map((e) => e.playerId),
    };
    expect(assignedIds.contains('hot'), isFalse);
  });

  test('previewUpNextPods returns up to 3 non-overlapping 4-player pods', () {
    final players = List.generate(
      12,
      (i) => _makePlayer('p$i', waitMinsAgo: 20 - i),
    );
    final pods = engine.previewUpNextPods(
      session: _makeSession(),
      sessionPlayers: players,
      sessionMatches: const [],
      podCount: 3,
    );
    expect(pods, hasLength(3));
    expect(pods[0], hasLength(4));
    expect(pods[1], hasLength(4));
    expect(pods[2], hasLength(4));
    final allIds = pods.expand((p) => p.map((e) => e.playerId)).toSet();
    expect(allIds, hasLength(12));
  });
}
