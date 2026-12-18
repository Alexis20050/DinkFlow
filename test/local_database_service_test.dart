import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

void main() {
  test('LocalDatabaseService persists players, sessions, matches, and standings offline',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('sheeshaball_local_test_');
    try {
      final db1 = LocalDatabaseService(directoryProvider: () async => tempDir);

      final p1 = await db1.createPlayer(fullName: 'Juan', gender: PlayerGender.male);
      final p2 = await db1.createPlayer(fullName: 'Maria', gender: PlayerGender.female);
      final p3 = await db1.createPlayer(fullName: 'Pedro', gender: PlayerGender.male);
      final p4 = await db1.createPlayer(fullName: 'Ana', gender: PlayerGender.female);

      final sessionId = await db1.createSession(
        name: 'Offline Test',
        format: 'doubles',
        category: SessionCategory.mixed,
        isRanked: false,
        matchmakingMode: MatchmakingMode.rotatingDoubles,
        partnerMode: 'rotating',
        targetScore: 11,
        winByTwo: true,
        bestOf: 1,
        restPeriodMinutes: 0,
        courtCount: 1,
        playerIds: [p1.id, p2.id, p3.id, p4.id],
      );

      final active = await db1.fetchActiveSessionData();
      expect(active.session?.id, sessionId);
      expect(active.courts.length, 1);

      final matchId = await db1.assignCourt(
        sessionId: sessionId,
        courtId: active.courts.first.id,
        format: 'doubles',
        isRanked: false,
        targetScore: 11,
        winByTwo: true,
        bestOf: 1,
        teamAPlayerIds: [p1.id, p2.id],
        teamBPlayerIds: [p3.id, p4.id],
      );

      final res = await db1.completeMatch(
        matchId: matchId,
        games: const [GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 7)],
        idempotencyKey: 'idem-1',
      );
      expect(res['winner_side'], 'A');

      // Idempotent replay does not double-count
      final replay = await db1.completeMatch(
        matchId: matchId,
        games: const [GameScoreInput(gameNumber: 1, teamAScore: 11, teamBScore: 7)],
        idempotencyKey: 'idem-1',
      );
      expect(replay['idempotent_replay'], isTrue);

      // Simulate app restart by creating a new LocalDatabaseService reading same dir
      final db2 = LocalDatabaseService(directoryProvider: () async => tempDir);
      final standings = await db2.fetchLeaderboard(
        format: 'doubles',
        period: 'session',
        sessionId: sessionId,
      );
      final juan = standings.firstWhere((e) => e.playerId == p1.id);
      final pedro = standings.firstWhere((e) => e.playerId == p3.id);
      expect(juan.wins, 1);
      expect(juan.losses, 0);
      expect(pedro.wins, 0);
      expect(pedro.losses, 1);

      // Atomic write leaves no leftover .tmp file
      final tmpFile = File('${tempDir.path}/sheeshaball_local_db.json.tmp');
      expect(await tmpFile.exists(), isFalse);

      // Backup export/restore round-trip works and preserves players
      final backupJson = await db2.exportFullDatabaseJson();
      final tempDir2 =
          await Directory.systemTemp.createTemp('sheeshaball_restore_test_');
      try {
        final db3 =
            LocalDatabaseService(directoryProvider: () async => tempDir2);
        await db3.restoreFromDatabaseJson(backupJson);
        final restoredPlayers = await db3.fetchPlayers();
        expect(restoredPlayers.length, 4);
      } finally {
        if (await tempDir2.exists()) {
          await tempDir2.delete(recursive: true);
        }
      }
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}
