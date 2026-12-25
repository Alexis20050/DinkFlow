import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/services/export_service.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/services/local_lan_server.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

void main() {
  test('LocalDatabaseService v2 operations: sub, duo, fees, late offset & undo',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('sheeshaball_v2_');
    addTearDown(() => tempDir.delete(recursive: true));

    final db = LocalDatabaseService(directoryProvider: () async => tempDir);

    final p1 = await db.createPlayer(
      fullName: 'Alex Cruz',
      skillLevel: SkillLevel.advanced,
      skillRating: 4.2,
      duprId: 'DUPR-101',
    );
    final p2 = await db.createPlayer(fullName: 'Bea Reyes', gender: PlayerGender.female);
    final p3 = await db.createPlayer(fullName: 'Carlo Lim');
    final p4 = await db.createPlayer(fullName: 'Dana Sy', gender: PlayerGender.female);
    final p5 = await db.createPlayer(fullName: 'Eli Tan');

    expect(p1.skillRating, 4.2);
    expect(p1.duprId, 'DUPR-101');

    final sessionId = await db.createSession(
      name: 'Friday Night Mix',
      format: 'doubles',
      category: SessionCategory.open,
      isRanked: true,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      feeMode: SessionFeeMode.fixed,
      feeAmount: 250,
      courtCount: 1,
      playerIds: [p1.id, p2.id, p3.id, p4.id, p5.id],
    );

    var state = await db.fetchActiveSessionData();
    expect(state.session?.joinCode, isNotNull);
    expect(state.session?.feeMode, SessionFeeMode.fixed);

    // Update court tier
    await db.updateCourtConfig(
      state.courts.first,
      name: 'Show Court',
      tier: CourtTier.competitive,
    );
    state = await db.fetchActiveSessionData();
    expect(state.courts.first.name, 'Show Court');
    expect(state.courts.first.tier, CourtTier.competitive);

    // Assign match & substitute p4 -> p5
    final matchId = await db.assignCourt(
      sessionId: sessionId,
      courtId: state.courts.first.id,
      format: 'doubles',
      isRanked: true,
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAPlayerIds: [p1.id, p2.id],
      teamBPlayerIds: [p3.id, p4.id],
    );

    final undoSnap = await db.captureLocalSnapshot();
    await db.substitutePlayerInMatch(
      matchId: matchId,
      outPlayerId: p4.id,
      inPlayerId: p5.id,
    );
    state = await db.fetchActiveSessionData();
    final subbedMatch = state.matches.firstWhere((m) => m.id == matchId);
    expect(subbedMatch.teamBPlayers.map((p) => p.id), contains(p5.id));
    expect(
      state.sessionPlayers.firstWhere((s) => s.playerId == p4.id).status,
      SessionAttendanceStatus.resting,
    );

    // Undo restores p4 into match
    await db.restoreLocalSnapshot(undoSnap);
    state = await db.fetchActiveSessionData();
    expect(
      state.matches.firstWhere((m) => m.id == matchId).teamBPlayers.map((p) => p.id),
      contains(p4.id),
    );

    // Complete match -> then add late joiner p6 and verify gamesOffset > 0
    await db.completeMatch(
      matchId: matchId,
      games: const [GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 8)],
      idempotencyKey: 'k-1',
    );
    final p6 = await db.createPlayer(fullName: 'Late Comers');
    await db.addSessionPlayer(sessionId, p6.id);
    state = await db.fetchActiveSessionData();
    final lateSp = state.sessionPlayers.firstWhere((s) => s.playerId == p6.id);
    expect(lateSp.gamesOffset, greaterThan(0));

    // Duo Link & Unlink
    await db.linkDuo(sessionId: sessionId, playerIdA: p1.id, playerIdB: p2.id);
    state = await db.fetchActiveSessionData();
    final sp1 = state.sessionPlayers.firstWhere((s) => s.playerId == p1.id);
    final sp2 = state.sessionPlayers.firstWhere((s) => s.playerId == p2.id);
    expect(sp1.partnerGroupId, isNotNull);
    expect(sp1.partnerGroupId, sp2.partnerGroupId);

    await db.unlinkDuo(sessionId: sessionId, playerId: p1.id);
    state = await db.fetchActiveSessionData();
    expect(
      state.sessionPlayers.firstWhere((s) => s.playerId == p2.id).partnerGroupId,
      isNull,
    );

    // Payment tracking & summary text
    await db.updatePaymentStatus(
      sessionId: sessionId,
      playerId: p1.id,
      status: PaymentStatus.paidEwallet,
      amountPaid: 250,
    );
    state = await db.fetchActiveSessionData();
    final summary = ExportService.buildUnpaidSummaryText(
      sessionName: state.session!.name,
      currencySymbol: '₱',
      perPlayerFee: 250,
      players: state.sessionPlayers,
    );
    expect(summary, contains('Settled: 1/6'));

    // DUPR CSV export
    final duprCsv = ExportService.buildDuprMatchesCsv(state.completedMatches);
    expect(duprCsv, contains('DUPR-101'));
    expect(duprCsv, contains('DOUBLES'));
  });

  test('LocalLanServer serves live queue state and accepts QR self-check-in',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('sheeshaball_lan_');
    addTearDown(() => tempDir.delete(recursive: true));

    final db = LocalDatabaseService(directoryProvider: () async => tempDir);
    final p1 = await db.createPlayer(fullName: 'Host One');
    await db.createSession(
      name: 'Gym LAN Night',
      format: 'doubles',
      category: SessionCategory.open,
      isRanked: false,
      matchmakingMode: MatchmakingMode.paddleStack,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      courtCount: 2,
      playerIds: [p1.id],
    );

    var mutatedCount = 0;
    final server = LocalLanServer(
      localDb: db,
      onMutated: () => mutatedCount++,
    );
    await server.start(port: 0);
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(client.close);

    // GET /api/state
    final stateReq = await client.get('127.0.0.1', server.port!, '/api/state');
    final stateRes = await stateReq.close();
    expect(stateRes.statusCode, 200);
    final stateJson = jsonDecode(await utf8.decoder.bind(stateRes).join())
        as Map<String, dynamic>;
    expect(stateJson['active'], isTrue);
    expect((stateJson['waiting'] as List).length, 1);

    // POST /api/checkin
    final checkinReq =
        await client.post('127.0.0.1', server.port!, '/api/checkin');
    checkinReq.headers.contentType = ContentType.json;
    checkinReq.write(jsonEncode({'fullName': 'QR Guest', 'gender': 'F'}));
    final checkinRes = await checkinReq.close();
    expect(checkinRes.statusCode, 200);
    expect(mutatedCount, 1);

    // Verify guest now appears in waiting list
    final data = await db.fetchActiveSessionData();
    expect(
      data.sessionPlayers.any((sp) => sp.player.fullName == 'QR Guest'),
      isTrue,
    );
  });

  test('Court Rent fee mode computes rate * courts * hours + extras / players',
      () {
    final session = PlayingSession(
      id: 's_rent',
      name: 'Rent Split Night',
      status: 'active',
      format: 'doubles',
      isRanked: false,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      feeMode: SessionFeeMode.courtRent,
      courtRentRate: 400,
      sessionHours: 2.0,
      extraFees: 100,
      startedAt: DateTime.utc(2026, 12, 24),
    );

    // 2 courts * 400/hr * 2h + 100 extras = 1700 total / 12 players = 141.67 -> 142
    final breakdown = session.computeFeeBreakdown(
      courtCount: 2,
      billablePlayers: 12,
    );
    expect(breakdown.totalCost, 1700.0);
    expect(breakdown.perPlayer, 142.0);
  });

  test('Court Rent 6 PM+ peak/lights surcharge auto-calculates overlap and overrides',
      () {
    // 5:00 PM local for 3 hours (5 PM - 8 PM) -> 2 peak hours from 6 PM onwards
    final start5pm = DateTime(2026, 12, 24, 17, 0);
    expect(
      PlayingSession.computePeakHours(startLocal: start5pm, sessionHours: 3.0),
      2.0,
    );
    // 5:30 PM for 2 hours -> 1.5 peak hours
    expect(
      PlayingSession.computePeakHours(
        startLocal: DateTime(2026, 12, 24, 17, 30),
        sessionHours: 2.0,
      ),
      1.5,
    );
    // 2:00 PM for 2 hours -> 0 peak hours
    expect(
      PlayingSession.computePeakHours(
        startLocal: DateTime(2026, 12, 24, 14, 0),
        sessionHours: 2.0,
      ),
      0.0,
    );

    final eveningSession = PlayingSession(
      id: 's_peak',
      name: '5 PM - 8 PM Lights',
      status: 'active',
      format: 'doubles',
      isRanked: false,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      feeMode: SessionFeeMode.courtRent,
      courtRentRate: 400,
      sessionHours: 3.0,
      extraFees: 0,
      peakSurchargePerHour: 100,
      peakStartHour: 18,
      startedAt: start5pm.toUtc(),
    );

    // 2 courts * 400 * 3h = 2400 base + 2 courts * 100 * 2 peak hrs = 400 -> 2800 / 12 = 233.33 -> 234
    final breakdown = eveningSession.computeFeeBreakdown(
      courtCount: 2,
      billablePlayers: 12,
    );
    expect(breakdown.peakHours, 2.0);
    expect(breakdown.peakSurchargeTotal, 400.0);
    expect(breakdown.totalCost, 2800.0);
    expect(breakdown.perPlayer, 234.0);
  });

  test(
      'LocalDatabaseService.removeCourt guards occupied/last court and clears match courtId',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('sheeshaball_delcourt_');
    addTearDown(() => tempDir.delete(recursive: true));

    final db = LocalDatabaseService(directoryProvider: () async => tempDir);
    final p1 = await db.createPlayer(fullName: 'P1');
    final p2 = await db.createPlayer(fullName: 'P2');

    final sessionId = await db.createSession(
      name: 'Court Delete Test',
      format: 'singles',
      category: SessionCategory.open,
      isRanked: false,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'fixed',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      courtCount: 2,
      playerIds: [p1.id, p2.id],
    );

    var state = await db.fetchActiveSessionData();
    expect(state.courts, hasLength(2));
    final court2 = state.courts[1];

    // Assign match on Court 2 -> cannot delete while occupied
    final matchId = await db.assignCourt(
      sessionId: sessionId,
      courtId: court2.id,
      format: 'singles',
      isRanked: false,
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAPlayerIds: [p1.id],
      teamBPlayerIds: [p2.id],
    );
    state = await db.fetchActiveSessionData();
    await expectLater(
      db.removeCourt(state.courts.firstWhere((c) => c.id == court2.id)),
      throwsException,
    );

    // Complete match on Court 2 -> now unoccupied, deletion succeeds and preserves match
    await db.completeMatch(
      matchId: matchId,
      games: const [GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 6)],
      idempotencyKey: 'delcourt_1',
    );
    state = await db.fetchActiveSessionData();
    await db.removeCourt(state.courts.firstWhere((c) => c.id == court2.id));

    state = await db.fetchActiveSessionData();
    expect(state.courts, hasLength(1));
    expect(state.matches, hasLength(1));
    expect(state.matches.first.courtId, isNull);

    // Cannot delete the last remaining court
    await expectLater(
      db.removeCourt(state.courts.first),
      throwsException,
    );
  });
}
