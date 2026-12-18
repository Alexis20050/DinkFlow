import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/features/matches/data/matches_repository.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/data/sessions_repository.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

final activeSessionProvider =
    AsyncNotifierProvider<SessionController, SessionStateData>(
  SessionController.new,
);

class SessionController extends AsyncNotifier<SessionStateData> {
  final _engine = const MatchmakingEngine();

  @override
  Future<SessionStateData> build() async {
    return ref.watch(sessionsRepositoryProvider).fetchActiveSessionData();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(sessionsRepositoryProvider).fetchActiveSessionData(),
    );
  }

  Future<void> createSession({
    required String name,
    required String format,
    SessionCategory category = SessionCategory.open,
    required bool isRanked,
    required MatchmakingMode matchmakingMode,
    required String partnerMode,
    required int targetScore,
    required bool winByTwo,
    int? scoreCap,
    required int bestOf,
    required int restPeriodMinutes,
    required int courtCount,
    required List<String> playerIds,
  }) async {
    await ref.read(sessionsRepositoryProvider).createSession(
          name: name,
          format: format,
          category: category,
          isRanked: isRanked,
          matchmakingMode: matchmakingMode,
          partnerMode: partnerMode,
          targetScore: targetScore,
          winByTwo: winByTwo,
          scoreCap: scoreCap,
          bestOf: bestOf,
          restPeriodMinutes: restPeriodMinutes,
          courtCount: courtCount,
          playerIds: playerIds,
        );
    await refresh();
  }

  Future<void> addPlayer(String playerId) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref
        .read(sessionsRepositoryProvider)
        .addSessionPlayer(session.id, playerId);
    await refresh();
  }

  Future<void> setPlayerStatus(
    String playerId,
    SessionAttendanceStatus status,
  ) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref
        .read(sessionsRepositoryProvider)
        .updatePlayerAvailability(session.id, playerId, status);
    await refresh();
  }

  Future<void> addCourt() async {
    final data = state.value;
    if (data?.session == null) return;
    final maxNum = data!.courts.isEmpty
        ? 0
        : data.courts.map((c) => c.courtNumber).reduce((a, b) => a > b ? a : b);
    await ref
        .read(sessionsRepositoryProvider)
        .addCourt(data.session!.id, maxNum + 1);
    await refresh();
  }

  Future<void> removeCourt(Court court) async {
    await ref.read(sessionsRepositoryProvider).removeCourt(court);
    await refresh();
  }

  Future<void> toggleCourtAvailability(Court court) async {
    final next = court.status == CourtStatus.unavailable
        ? CourtStatus.available
        : CourtStatus.unavailable;
    await ref.read(sessionsRepositoryProvider).setCourtStatus(court, next);
    await refresh();
  }

  MatchmakingResult generateProposals({MatchmakingMode? modeOverride, int? seed}) {
    final data = state.value;
    if (data == null || data.session == null) {
      return const MatchmakingResult(proposals: [], waitingQueue: []);
    }
    return _engine.generate(
      session: data.session!,
      courts: data.courts,
      sessionPlayers: data.sessionPlayers,
      sessionMatches: data.matches,
      modeOverride: modeOverride,
      seed: seed,
    );
  }

  Future<void> assignProposal(
    ProposedMatch proposal, {
    bool startImmediately = true,
  }) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).assignCourt(
          sessionId: session.id,
          courtId: proposal.court.id,
          format: proposal.format,
          isRanked: session.isRanked,
          targetScore: session.targetScore,
          winByTwo: session.winByTwo,
          scoreCap: session.scoreCap,
          bestOf: session.bestOf,
          teamAPlayerIds: proposal.teamA.map((e) => e.playerId).toList(),
          teamBPlayerIds: proposal.teamB.map((e) => e.playerId).toList(),
          startImmediately: startImmediately,
        );
    await refresh();
  }

  Future<void> assignAllProposals(List<ProposedMatch> proposals) async {
    for (final p in proposals) {
      await assignProposal(p);
    }
  }

  Future<void> startMatch(String matchId) async {
    await ref.read(sessionsRepositoryProvider).startMatch(matchId);
    await refresh();
  }

  Future<void> cancelMatch(String matchId, {String? reason}) async {
    await ref
        .read(sessionsRepositoryProvider)
        .cancelMatch(matchId, reason: reason);
    await refresh();
  }

  Future<void> completeMatch({
    required String matchId,
    required List<GameScoreInput> games,
    String status = 'completed',
    String? winnerSide,
    bool walkoverCountsForStats = false,
    required String idempotencyKey,
  }) async {
    await ref.read(matchesRepositoryProvider).completeMatch(
          matchId: matchId,
          games: games,
          status: status,
          winnerSide: winnerSide,
          walkoverCountsForStats: walkoverCountsForStats,
          idempotencyKey: idempotencyKey,
        );
    await refresh();
    // Refresh players so updated Elo & W/L appear immediately
    ref.invalidate(playersProvider);
  }

  Future<void> endSession() async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).endSession(session.id);
    await refresh();
  }
}
