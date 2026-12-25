import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/share_card_service.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/settings/presentation/settings_screen.dart';
import 'package:sheeshaball/features/tournaments/data/tournaments_repository.dart';

class SessionAward {
  const SessionAward({
    required this.emoji,
    required this.title,
    required this.winner,
    required this.detail,
  });

  final String emoji;
  final String title;
  final String winner;
  final String detail;
}

class SessionRecapScreen extends ConsumerStatefulWidget {
  const SessionRecapScreen({super.key, required this.data});

  final SessionStateData data;

  @override
  ConsumerState<SessionRecapScreen> createState() => _SessionRecapScreenState();
}

class _SessionRecapScreenState extends ConsumerState<SessionRecapScreen> {
  final _cardKey = GlobalKey();
  bool _sharing = false;
  bool _launchingBracket = false;

  List<({Player player, int wins, int losses, int pointDiff, int maxStreak})>
      _computeStandings() {
    final completed = widget.data.completedMatches;
    final playersMap = <String, Player>{
      for (final sp in widget.data.sessionPlayers) sp.playerId: sp.player,
    };
    final stats = <String, ({int w, int l, int diff, int cur, int maxS})>{};

    for (final m in completed.reversed) {
      if (m.winnerSide == null) continue;
      final diffA = m.teamAScore - m.teamBScore;
      for (final p in m.teamAPlayers) {
        playersMap.putIfAbsent(p.id, () => p);
        final prev = stats[p.id] ?? (w: 0, l: 0, diff: 0, cur: 0, maxS: 0);
        final won = m.winnerSide == 'A';
        final nextCur = won ? prev.cur + 1 : 0;
        stats[p.id] = (
          w: prev.w + (won ? 1 : 0),
          l: prev.l + (won ? 0 : 1),
          diff: prev.diff + diffA,
          cur: nextCur,
          maxS: nextCur > prev.maxS ? nextCur : prev.maxS,
        );
      }
      for (final p in m.teamBPlayers) {
        playersMap.putIfAbsent(p.id, () => p);
        final prev = stats[p.id] ?? (w: 0, l: 0, diff: 0, cur: 0, maxS: 0);
        final won = m.winnerSide == 'B';
        final nextCur = won ? prev.cur + 1 : 0;
        stats[p.id] = (
          w: prev.w + (won ? 1 : 0),
          l: prev.l + (won ? 0 : 1),
          diff: prev.diff - diffA,
          cur: nextCur,
          maxS: nextCur > prev.maxS ? nextCur : prev.maxS,
        );
      }
    }

    final list = stats.entries.map((e) {
      final p = playersMap[e.key]!;
      return (
        player: p,
        wins: e.value.w,
        losses: e.value.l,
        pointDiff: e.value.diff,
        maxStreak: e.value.maxS,
      );
    }).toList();

    list.sort((a, b) {
      final w = b.wins.compareTo(a.wins);
      if (w != 0) return w;
      final d = b.pointDiff.compareTo(a.pointDiff);
      if (d != 0) return d;
      return (b.wins + b.losses).compareTo(a.wins + a.losses);
    });
    return list;
  }

  List<SessionAward> _computeAwards(
    List<({Player player, int wins, int losses, int pointDiff, int maxStreak})>
        standings,
  ) {
    final awards = <SessionAward>[];
    if (standings.isEmpty) return awards;

    final mvp = standings.first;
    awards.add(SessionAward(
      emoji: '👑',
      title: 'Session MVP',
      winner: mvp.player.shortName,
      detail:
          '${mvp.wins}W–${mvp.losses}L (${mvp.pointDiff >= 0 ? '+' : ''}${mvp.pointDiff} pts)',
    ));

    final hot = List.of(standings)
      ..sort((a, b) => b.maxStreak.compareTo(a.maxStreak));
    if (hot.first.maxStreak >= 2) {
      awards.add(SessionAward(
        emoji: '🔥',
        title: 'Hot Hand',
        winner: hot.first.player.shortName,
        detail: '${hot.first.maxStreak}-game win streak',
      ));
    }

    final ironman = List.of(standings)
      ..sort((a, b) => (b.wins + b.losses).compareTo(a.wins + a.losses));
    awards.add(SessionAward(
      emoji: '⚡',
      title: 'Ironman',
      winner: ironman.first.player.shortName,
      detail: '${ironman.first.wins + ironman.first.losses} games played',
    ));

    return awards;
  }

  Future<void> _shareCard() async {
    setState(() => _sharing = true);
    try {
      await ShareCardService.shareRepaintBoundary(
        boundaryKey: _cardKey,
        fileName: 'sheeshaball_recap.png',
        subject: '${widget.data.session?.name ?? 'Open Play'} Recap',
        text: 'Open Play Recap powered by ${AppConstants.appName}!',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _launchPlayoffBracket(
    List<({Player player, int wins, int losses, int pointDiff, int maxStreak})>
        standings,
  ) async {
    final session = widget.data.session;
    if (session == null) return;
    final isSingles = session.format == 'singles';
    final teamSize = isSingles ? 1 : 2;
    final pool = standings.map((s) => s.player).toList();
    if (pool.length < teamSize * 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Need at least ${teamSize * 2} players with completed matches for a playoff bracket.',
          ),
        ),
      );
      return;
    }

    setState(() => _launchingBracket = true);
    try {
      // Take top 4 or 8 players (or largest even subset up to 8)
      final takeCount = isSingles
          ? pool.length.clamp(2, 8)
          : (pool.length >= 8 ? 8 : (pool.length ~/ 2) * 2);
      final selected = pool.take(takeCount).toList();
      final teams = <List<Player>>[];
      for (var i = 0; i < selected.length; i += teamSize) {
        teams.add(selected.sublist(i, i + teamSize));
      }

      final id = await ref.read(tournamentsRepositoryProvider).createTournament(
            name: '${session.name} • Playoff Finals',
            format: 'single_elimination',
            matchFormat: session.format,
            seedingMode: 'manual',
            hasThirdPlace: teams.length >= 4,
            isRanked: session.isRanked,
            targetScore: session.targetScore,
            winByTwo: session.winByTwo,
            teamPlayersList: teams,
          );
      if (mounted) {
        context.push('/tournaments/$id');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create bracket: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _launchingBracket = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.data.session;
    final clubName =
        ref.watch(clubNameProvider).value ?? AppConstants.appTagline;
    final standings = _computeStandings();
    final awards = _computeAwards(standings);
    final completedCount = widget.data.completedMatches.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Session Wrap-Up'),
        actions: [
          IconButton(
            tooltip: 'Share Recap Card',
            icon: const Icon(Icons.share_outlined),
            onPressed: _sharing ? null : _shareCard,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Branded Shareable Recap Card
          RepaintBoundary(
            key: _cardKey,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                color: AppColors.primaryNavy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CourtAccentBar(height: 5),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SheeshaballLogo(size: 32),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      clubName.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.accentGold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                    Text(
                                      session?.name ?? 'Open Play Recap',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _RecapPill('$completedCount Games'),
                              _RecapPill(
                                '${widget.data.sessionPlayers.length} Players',
                              ),
                              _RecapPill('${widget.data.courts.length} Courts'),
                            ],
                          ),
                          if (awards.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            ...awards.map(
                              (a) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(a.emoji,
                                          style: const TextStyle(fontSize: 18)),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              a.title.toUpperCase(),
                                              style: const TextStyle(
                                                color: AppColors.accentGold,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            Text(
                                              '${a.winner} • ${a.detail}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (standings.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Text(
                              'TOP STANDINGS',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            ...standings.take(5).toList().asMap().entries.map(
                                  (e) => Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 2),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 26,
                                          child: Text(
                                            '#${e.key + 1}',
                                            style: AppTextStyles.tabular
                                                .copyWith(
                                              color: AppColors.accentGold,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            '${e.value.player.shortName}  ★${StarRatingHelper.starsForPlayer(elo: e.value.player.doublesRating, explicitSkillRating: e.value.player.skillRating, rankedMatchesPlayed: e.value.player.doublesRankedMatches).toStringAsFixed(1)}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${e.value.wins}W–${e.value.losses}L  (${e.value.pointDiff >= 0 ? '+' : ''}${e.value.pointDiff})',
                                          style: AppTextStyles.tabular.copyWith(
                                            color: Colors.white70,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _sharing ? null : _shareCard,
            icon: const Icon(Icons.share),
            label: Text(_sharing
                ? 'Preparing Card...'
                : 'Share Recap Card (Messenger / IG / Viber)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _launchingBracket
                ? null
                : () => _launchPlayoffBracket(standings),
            icon: const Icon(Icons.emoji_events_outlined),
            label: Text(
              _launchingBracket
                  ? 'Seeding Bracket...'
                  : 'Launch Playoff Bracket from Top Players',
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

class _RecapPill extends StatelessWidget {
  const _RecapPill(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: AppTextStyles.tabular.copyWith(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
