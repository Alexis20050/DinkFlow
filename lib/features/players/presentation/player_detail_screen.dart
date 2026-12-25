import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/share_card_service.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/players/data/players_repository.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';

class PlayerDetailScreen extends ConsumerStatefulWidget {
  const PlayerDetailScreen({super.key, required this.playerId});

  final String playerId;

  @override
  ConsumerState<PlayerDetailScreen> createState() => _PlayerDetailScreenState();
}

class _PlayerDetailScreenState extends ConsumerState<PlayerDetailScreen> {
  final _cardKey = GlobalKey();

  Future<void> _sharePlayerCard(String name) async {
    try {
      await ShareCardService.shareRepaintBoundary(
        boundaryKey: _cardKey,
        fileName: 'sheeshaball_player_${widget.playerId}.png',
        subject: '$name • Sheeshaball Stats',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(playersProvider);
    final playerId = widget.playerId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Player Stats'),
        actions: [
          IconButton(
            tooltip: 'Share Player Card',
            icon: const Icon(Icons.share_outlined),
            onPressed: () {
              final p = playersAsync.value
                  ?.where((e) => e.id == playerId)
                  .firstOrNull;
              if (p != null) _sharePlayerCard(p.displayName);
            },
          ),
        ],
      ),
      body: playersAsync.when(
        loading: () => const LoadingStateView(),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.read(playersProvider.notifier).refresh(),
        ),
        data: (players) {
          final player =
              players.where((p) => p.id == playerId).firstOrNull;
          if (player == null) {
            return const EmptyStateView(
              icon: Icons.person_off_outlined,
              title: 'Player not found',
              subtitle: 'This player may have been removed.',
            );
          }

          final stars = StarRatingHelper.starsForPlayer(
            elo: player.doublesRating,
            explicitSkillRating: player.skillRating,
            rankedMatchesPlayed: player.doublesRankedMatches,
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              RepaintBoundary(
                key: _cardKey,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            PlayerAvatar(name: player.fullName, radius: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    player.displayName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  StarRatingBadge(
                                    stars: stars,
                                    showLabel: true,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _StatBox(
                                label: 'Games',
                                value: '${player.totalMatches}',
                                sub: 'Total played',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StatBox(
                                label: 'Record',
                                value: '${player.wins}–${player.losses}',
                                sub:
                                    '${player.winPercentage.toStringAsFixed(0)}% win',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StatBox(
                                label: 'Streak',
                                value: '${player.currentStreak}',
                                sub: 'Current wins',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const SectionHeader(title: 'Star Rating Trend'),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: ref
                    .read(playersRepositoryProvider)
                    .fetchPlayerRatingHistory(player.id),
                builder: (context, snap) {
                  final points = snap.data ?? [];
                  if (points.length < 2) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(
                          'Play 2+ ranked matches to unlock your Star Rating trend.',
                        ),
                      ),
                    );
                  }
                  final spots = points.asMap().entries.map((e) {
                    final elo = (e.value['new_rating'] as num).toInt();
                    final starVal = StarRatingHelper.starsFromElo(elo);
                    return FlSpot(e.key.toDouble(), starVal);
                  }).toList();
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
                      child: SizedBox(
                        height: 150,
                        child: LineChart(
                          LineChartData(
                            minY: 1.5,
                            maxY: 5.0,
                            gridData: const FlGridData(show: true),
                            borderData: FlBorderData(show: false),
                            titlesData: const FlTitlesData(
                              topTitles: AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              rightTitles: AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                            ),
                            lineBarsData: [
                              LineChartBarData(
                                spots: spots,
                                isCurved: true,
                                color: AppColors.courtGold,
                                barWidth: 3,
                                dotData: const FlDotData(show: true),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              const SectionHeader(title: 'Partners & Head-to-Head'),
              const SizedBox(height: 8),
              FutureBuilder(
                future: ref
                    .read(playersRepositoryProvider)
                    .fetchPlayerDetailedAnalytics(player.id),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Calculating partner & H2H stats...'),
                      ),
                    );
                  }
                  final analytics = snap.data;
                  if (analytics == null ||
                      (analytics.partners.isEmpty &&
                          analytics.opponents.isEmpty)) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                            'Complete matches to unlock partner & H2H stats.'),
                      ),
                    );
                  }
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Avg Point Differential: ${analytics.avgPointDiff >= 0 ? '+' : ''}${analytics.avgPointDiff.toStringAsFixed(1)}',
                            style: AppTextStyles.tabular
                                .copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (analytics.partners.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Text('Top Partners',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            ...analytics.partners.map((p) {
                              final pct = (p.wins / p.matches * 100).round();
                              return Text(
                                '• ${p.name}: ${p.wins}W–${p.matches - p.wins}L ($pct%)',
                                style: Theme.of(context).textTheme.bodySmall,
                              );
                            }),
                          ],
                          if (analytics.opponents.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Text('Head-to-Head Opponents',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            ...analytics.opponents.map((o) {
                              return Text(
                                '• vs ${o.name}: ${o.wins}W–${o.matches - o.wins}L',
                                style: Theme.of(context).textTheme.bodySmall,
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              const SectionHeader(title: 'Recent Matches'),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: ref
                    .read(playersRepositoryProvider)
                    .fetchPlayerMatchHistory(player.id),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const LoadingStateView(message: 'Loading matches...');
                  }
                  final rows = snap.data ?? [];
                  if (rows.isEmpty) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No match history yet.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return Column(
                    children: rows.map((r) {
                      final m = r['matches'] as Map<String, dynamic>;
                      final side = r['side'] as String;
                      final winner = m['winner_side'] as String?;
                      final won = winner == side;
                      final scoreA = m['team_a_score'];
                      final scoreB = m['team_b_score'];
                      final completedAt = m['completed_at'] != null
                          ? DateTime.parse(m['completed_at'] as String)
                          : null;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: StatusBadge(
                              label: winner == null
                                  ? (m['status'] as String).toUpperCase()
                                  : (won ? 'WIN' : 'LOSS'),
                              color: winner == null
                                  ? AppColors.warning
                                  : (won ? AppColors.success : AppColors.error),
                            ),
                            title: Text(
                              '${(m['format'] as String).toUpperCase()} • $scoreA – $scoreB',
                              style: AppTextStyles.tabular
                                  .copyWith(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              completedAt != null
                                  ? AppConstants.formatManilaDateTime(
                                      completedAt)
                                  : 'In Progress / Pending',
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTextStyles.tabular
                .copyWith(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(
            sub,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
