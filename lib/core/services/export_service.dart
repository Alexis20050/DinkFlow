import 'dart:convert';
import 'dart:io';

import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ExportService {
  const ExportService._();

  static String _csvEscape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String buildPlayersCsv(List<Player> players) {
    final buf = StringBuffer();
    buf.writeln(
      'Player ID,Full Name,Nickname,Skill Level,Doubles MMR,Singles MMR,Total Matches,Wins,Losses,Win %,Current Streak,Archived',
    );
    for (final p in players) {
      buf.writeln([
        p.id,
        _csvEscape(p.fullName),
        _csvEscape(p.nickname ?? ''),
        p.initialSkillLevel.label,
        p.doublesRating,
        p.singlesRating,
        p.totalMatches,
        p.wins,
        p.losses,
        p.winPercentage.toStringAsFixed(1),
        p.currentStreak,
        p.isArchived,
      ].join(','));
    }
    return buf.toString();
  }

  static String buildMatchesCsv(List<MatchRecord> matches) {
    final buf = StringBuffer();
    buf.writeln(
      'Match ID,Format,Ranked,Status,Team A,Team B,Team A Score,Team B Score,Winner Side,Completed At (Asia/Manila)',
    );
    for (final m in matches) {
      buf.writeln([
        m.id,
        m.format,
        m.isRanked,
        m.status,
        _csvEscape(m.teamALabel),
        _csvEscape(m.teamBLabel),
        m.teamAScore,
        m.teamBScore,
        m.winnerSide ?? '',
        m.completedAt != null
            ? _csvEscape(AppConstants.formatManilaDateTime(m.completedAt!))
            : '',
      ].join(','));
    }
    return buf.toString();
  }

  /// Builds a DUPR-compatible CSV for club match uploads.
  static String buildDuprMatchesCsv(List<MatchRecord> matches) {
    final buf = StringBuffer();
    buf.writeln(
      'Match Date,Match Type,Team 1 Player 1,Team 1 Player 1 DUPR,Team 1 Player 2,Team 1 Player 2 DUPR,Team 2 Player 1,Team 2 Player 1 DUPR,Team 2 Player 2,Team 2 Player 2 DUPR,Team 1 Game 1,Team 2 Game 1',
    );
    for (final m in matches) {
      if (m.status != 'completed') continue;
      final a1 = m.teamAPlayers.isNotEmpty ? m.teamAPlayers[0] : null;
      final a2 = m.teamAPlayers.length > 1 ? m.teamAPlayers[1] : null;
      final b1 = m.teamBPlayers.isNotEmpty ? m.teamBPlayers[0] : null;
      final b2 = m.teamBPlayers.length > 1 ? m.teamBPlayers[1] : null;
      final dateStr = m.completedAt != null
          ? AppConstants.formatLocalDate(m.completedAt!)
          : '';
      buf.writeln([
        _csvEscape(dateStr),
        m.format == 'singles' ? 'SINGLES' : 'DOUBLES',
        _csvEscape(a1?.fullName ?? ''),
        _csvEscape(a1?.duprId ?? ''),
        _csvEscape(a2?.fullName ?? ''),
        _csvEscape(a2?.duprId ?? ''),
        _csvEscape(b1?.fullName ?? ''),
        _csvEscape(b1?.duprId ?? ''),
        _csvEscape(b2?.fullName ?? ''),
        _csvEscape(b2?.duprId ?? ''),
        m.teamAScore,
        m.teamBScore,
      ].join(','));
    }
    return buf.toString();
  }

  /// Formats a clean group-chat friendly payment reminder & summary.
  static String buildUnpaidSummaryText({
    required String sessionName,
    required String currencySymbol,
    required double perPlayerFee,
    required List<SessionPlayer> players,
  }) {
    final paid = players.where((p) => p.paymentStatus.isSettled).toList();
    final unpaid = players.where((p) => !p.paymentStatus.isSettled).toList();
    final buf = StringBuffer();
    buf.writeln('$sessionName — Fee Summary ($currencySymbol${perPlayerFee.toStringAsFixed(0)}/player)');
    buf.writeln('Settled: ${paid.length}/${players.length}');
    if (unpaid.isNotEmpty) {
      buf.writeln('\nPending Payment (${unpaid.length}):');
      for (final sp in unpaid) {
        buf.writeln('• ${sp.player.displayName}');
      }
    } else {
      buf.writeln('\nAll players settled!');
    }
    return buf.toString().trim();
  }

  static String buildBackupJson({
    required List<Player> players,
    required List<MatchRecord> matches,
  }) {
    final data = {
      'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
      'app': AppConstants.appName,
      'players': players
          .map((p) => {
                'id': p.id,
                'full_name': p.fullName,
                'nickname': p.nickname,
                'skill_level': p.initialSkillLevel.label,
                'doubles_rating': p.doublesRating,
                'singles_rating': p.singlesRating,
                'wins': p.wins,
                'losses': p.losses,
                'is_archived': p.isArchived,
              })
          .toList(),
      'matches': matches
          .map((m) => {
                'id': m.id,
                'format': m.format,
                'is_ranked': m.isRanked,
                'status': m.status,
                'team_a': m.teamALabel,
                'team_b': m.teamBLabel,
                'team_a_score': m.teamAScore,
                'team_b_score': m.teamBScore,
                'winner_side': m.winnerSide,
                'completed_at': m.completedAt?.toIso8601String(),
              })
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  static Future<void> shareMatchHistoryCsv({
    required List<MatchRecord> matches,
    required List<Player> players,
  }) async {
    final dir = await getTemporaryDirectory();
    final matchesFile = File('${dir.path}/sheeshaball_matches.csv');
    final playersFile = File('${dir.path}/sheeshaball_players.csv');
    final jsonFile = File('${dir.path}/sheeshaball_backup.json');

    await matchesFile.writeAsString(buildMatchesCsv(matches));
    await playersFile.writeAsString(buildPlayersCsv(players));
    await jsonFile.writeAsString(
      buildBackupJson(players: players, matches: matches),
    );

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(matchesFile.path),
          XFile(playersFile.path),
          XFile(jsonFile.path),
        ],
        subject: 'Sheeshaball Export',
      ),
    );
  }
}
