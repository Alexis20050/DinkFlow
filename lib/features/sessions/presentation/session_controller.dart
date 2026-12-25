import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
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
  final List<({String label, String snapshot})> _undoRing = [];

  bool get canUndo => _undoRing.isNotEmpty;
  String? get lastUndoLabel => _undoRing.isEmpty ? null : _undoRing.last.label;

  Future<void> _pushUndo(String label) async {
    final snap =
        await ref.read(sessionsRepositoryProvider).captureUndoSnapshot();
    if (snap == null) return;
    _undoRing.add((label: label, snapshot: snap));
    if (_undoRing.length > 10) _undoRing.removeAt(0);
  }

  Future<bool> undoLastAction() async {
    if (_undoRing.isEmpty) return false;
    final entry = _undoRing.removeLast();
    await ref
        .read(sessionsRepositoryProvider)
        .restoreUndoSnapshot(entry.snapshot);
    await refresh();
    ref.invalidate(playersProvider);
    return true;
  }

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
    int? maxConsecutiveWins = 2,
    int targetMatchMinutes = 15,
    bool autoStage = true,
    SessionFeeMode feeMode = SessionFeeMode.none,
    double feeAmount = 0,
    double courtRentRate = 0,
    double sessionHours = 2.0,
    double extraFees = 0,
    double peakSurchargePerHour = 0,
    int peakStartHour = 18,
    double? peakHoursOverride,
    String currencySymbol = '₱',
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
          maxConsecutiveWins: maxConsecutiveWins,
          targetMatchMinutes: targetMatchMinutes,
          autoStage: autoStage,
          feeMode: feeMode,
          feeAmount: feeAmount,
          courtRentRate: courtRentRate,
          sessionHours: sessionHours,
          extraFees: extraFees,
          peakSurchargePerHour: peakSurchargePerHour,
          peakStartHour: peakStartHour,
          peakHoursOverride: peakHoursOverride,
          currencySymbol: currencySymbol,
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
    final data = state.value;
    if (data != null && data.courts.length <= 1) {
      throw const ValidationException(
        'Keep at least 1 court in an active session.',
      );
    }
    if (court.isOccupied || court.currentMatchId != null) {
      throw const ValidationException(
        'Cannot remove an occupied court. Complete, cancel, or reassign its match first.',
      );
    }
    await _pushUndo('Delete ${court.name}');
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
    await _pushUndo('Match cancelled');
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
    await _pushUndo('Score recorded');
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

  Future<void> swapQueueOrder(String playerIdA, String playerIdB) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).swapQueueOrder(
          sessionId: session.id,
          playerIdA: playerIdA,
          playerIdB: playerIdB,
        );
    await refresh();
  }

  Future<void> updateCourtConfig(
    Court court, {
    String? name,
    CourtTier? tier,
    MatchmakingMode? modeOverride,
    bool clearModeOverride = false,
  }) async {
    await ref.read(sessionsRepositoryProvider).updateCourtConfig(
          court,
          name: name,
          tier: tier,
          modeOverride: modeOverride,
          clearModeOverride: clearModeOverride,
        );
    await refresh();
  }

  Future<void> substitutePlayer({
    required String matchId,
    required String outPlayerId,
    required String inPlayerId,
    bool markOutAsResting = true,
  }) async {
    await _pushUndo('Player substituted');
    await ref.read(sessionsRepositoryProvider).substitutePlayerInMatch(
          matchId: matchId,
          outPlayerId: outPlayerId,
          inPlayerId: inPlayerId,
          markOutAsResting: markOutAsResting,
        );
    await refresh();
  }

  Future<void> linkDuo(String playerIdA, String playerIdB) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).linkDuo(
          sessionId: session.id,
          playerIdA: playerIdA,
          playerIdB: playerIdB,
        );
    await refresh();
  }

  Future<void> unlinkDuo(String playerId) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref
        .read(sessionsRepositoryProvider)
        .unlinkDuo(sessionId: session.id, playerId: playerId);
    await refresh();
  }

  Future<void> updatePaymentStatus(
    String playerId,
    PaymentStatus status, {
    double? amountPaid,
  }) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).updatePaymentStatus(
          sessionId: session.id,
          playerId: playerId,
          status: status,
          amountPaid: amountPaid,
        );
    await refresh();
  }

  Future<void> updateSessionFees({
    required SessionFeeMode feeMode,
    required double feeAmount,
    double? courtRentRate,
    double? sessionHours,
    double? extraFees,
    double? peakSurchargePerHour,
    int? peakStartHour,
    double? peakHoursOverride,
    bool updatePeakHoursOverride = false,
    String? currencySymbol,
  }) async {
    final session = state.value?.session;
    if (session == null) return;
    await ref.read(sessionsRepositoryProvider).updateSessionFees(
          sessionId: session.id,
          feeMode: feeMode,
          feeAmount: feeAmount,
          courtRentRate: courtRentRate,
          sessionHours: sessionHours,
          extraFees: extraFees,
          peakSurchargePerHour: peakSurchargePerHour,
          peakStartHour: peakStartHour,
          peakHoursOverride: peakHoursOverride,
          updatePeakHoursOverride: updatePeakHoursOverride,
          currencySymbol: currencySymbol,
        );
    await refresh();
  }

  Future<String?> endSession() async {
    final session = state.value?.session;
    if (session == null) return null;
    final endedId = session.id;
    await ref.read(sessionsRepositoryProvider).endSession(endedId);
    await refresh();
    return endedId;
  }
}
