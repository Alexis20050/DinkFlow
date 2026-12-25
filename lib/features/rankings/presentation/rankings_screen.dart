import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/rankings/data/rankings_repository.dart';
import 'package:sheeshaball/features/rankings/domain/leaderboard_entry.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

class RankingsScreen extends ConsumerStatefulWidget {
  const RankingsScreen({super.key});

  @override
  ConsumerState<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends ConsumerState<RankingsScreen> {
  String _format = 'doubles';
  String _period = 'session';
  String _sortMode = 'standings'; // standings | elo
  String _search = '';
  Future<List<LeaderboardEntry>>? _future;
  String? _cachedKey;

  void _ensureFuture(String effectivePeriod, String? activeSessionId, {bool force = false}) {
    final key = '$_format|$effectivePeriod|${effectivePeriod == 'session' ? activeSessionId : ''}';
    if (!force && _future != null && _cachedKey == key) return;
    _cachedKey = key;
    _future = ref.read(rankingsRepositoryProvider).fetchLeaderboard(
          format: _format,
          period: effectivePeriod,
          sessionId: effectivePeriod == 'session' ? activeSessionId : null,
          minMatches: 0,
        );
  }

  @override
  Widget build(BuildContext context) {
    final activeSessionId =
        ref.watch(activeSessionProvider).value?.session?.id;
    final effectivePeriod =
        (_period == 'session' && activeSessionId == null) ? 'all_time' : _period;
    _ensureFuture(effectivePeriod, activeSessionId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Standings'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                              value: 'doubles', label: Text('Doubles')),
                          ButtonSegment(
                              value: 'singles', label: Text('Singles')),
                        ],
                        selected: {_format},
                        onSelectionChanged: (s) =>
                            setState(() => _format = s.first),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (activeSessionId != null) ...[
                        ChoiceChip(
                          label: const Text('Current Session'),
                          selected: effectivePeriod == 'session',
                          onSelected: (_) =>
                              setState(() => _period = 'session'),
                        ),
                        const SizedBox(width: 6),
                      ],
                      ChoiceChip(
                        label: const Text('All-Time'),
                        selected: effectivePeriod == 'all_time',
                        onSelected: (_) =>
                            setState(() => _period = 'all_time'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('This Month'),
                        selected: effectivePeriod == 'monthly',
                        onSelected: (_) => setState(() => _period = 'monthly'),
                      ),
                      const SizedBox(width: 10),
                      FilterChip(
                        label: const Text('By Stars ★'),
                        selected: _sortMode == 'elo',
                        onSelected: (v) => setState(
                          () => _sortMode = v ? 'elo' : 'standings',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search player...',
                    prefixIcon: Icon(Icons.search, size: 20),
                    isDense: true,
                  ),
                  onChanged: (v) =>
                      setState(() => _search = v.trim().toLowerCase()),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: FutureBuilder<List<LeaderboardEntry>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const LoadingStateView(
                      message: 'Loading standings...');
                }
                if (snap.hasError) {
                  return ErrorStateView(
                    message: snap.error.toString(),
                    onRetry: () => setState(() => _ensureFuture(effectivePeriod, activeSessionId, force: true)),
                  );
                }

                var list = (snap.data ?? []).where((e) {
                  if (_search.isEmpty) return true;
                  return e.displayName.toLowerCase().contains(_search);
                }).toList();

                if (_sortMode == 'elo') {
                  list.sort((a, b) {
                    final r = b.rating.compareTo(a.rating);
                    if (r != 0) return r;
                    return b.wins.compareTo(a.wins);
                  });
                } else {
                  // Sort by Wins, then Win %, then Games Played (pure game standings)
                  list.sort((a, b) {
                    final w = b.wins.compareTo(a.wins);
                    if (w != 0) return w;
                    final wp = b.winPercentage.compareTo(a.winPercentage);
                    if (wp != 0) return wp;
                    return b.matchesPlayed.compareTo(a.matchesPlayed);
                  });
                }

                if (list.isEmpty) {
                  return const EmptyStateView(
                    icon: Icons.leaderboard_outlined,
                    title: 'No standings yet',
                    subtitle: 'Finish a game to see everyone’s standings here.',
                  );
                }

                final showPodium = _search.isEmpty && list.length >= 2;
                final podiumEntries =
                    showPodium ? list.take(3).toList() : <LeaderboardEntry>[];
                final remainder = showPodium ? list.skip(3).toList() : list;

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (showPodium) ...[
                      _StandingsPodium(
                        entries: podiumEntries,
                        showStars: _sortMode == 'elo',
                        onTapPlayer: (id) => context.push('/players/$id'),
                      ),
                      if (remainder.isNotEmpty) const SizedBox(height: 14),
                    ],
                    ...remainder.asMap().entries.map((entry) {
                      final e = entry.value;
                      final rank = (showPodium ? 4 : 1) + entry.key;
                      final rankColor = switch (rank) {
                        1 => AppColors.accentGold,
                        2 => const Color(0xFF94A3B8),
                        3 => const Color(0xFFB45309),
                        _ => Theme.of(context).colorScheme.outline,
                      };
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => context.push('/players/${e.playerId}'),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: rank <= 3
                                          ? rankColor.withValues(alpha: 0.16)
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '#$rank',
                                      style: AppTextStyles.tabular.copyWith(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: rankColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          e.displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Text(
                                              '${e.matchesPlayed} GP',
                                              style: AppTextStyles.tabular
                                                  .copyWith(
                                                fontSize: 12,
                                                color: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.color,
                                              ),
                                            ),
                                            if (e.recentForm.isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              ...e.recentForm
                                                  .split('')
                                                  .map((c) => Container(
                                                        width: 15,
                                                        height: 15,
                                                        margin: const EdgeInsets
                                                            .only(right: 2),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: (c == 'W'
                                                                  ? AppColors
                                                                      .success
                                                                  : AppColors
                                                                      .error)
                                                              .withValues(
                                                                  alpha: 0.14),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                        ),
                                                        alignment:
                                                            Alignment.center,
                                                        child: Text(
                                                          c,
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: c == 'W'
                                                                ? AppColors
                                                                    .success
                                                                : AppColors
                                                                    .error,
                                                          ),
                                                        ),
                                                      )),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (_sortMode == 'elo') ...[
                                        StarRatingBadge(
                                          stars: StarRatingHelper.starsFromElo(
                                              e.rating),
                                          compact: true,
                                        ),
                                        const SizedBox(height: 3),
                                      ],
                                      Text(
                                        '${e.wins}W–${e.losses}L',
                                        style: AppTextStyles.tabular.copyWith(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '${e.winPercentage.toStringAsFixed(0)}% win',
                                        style: AppTextStyles.tabular.copyWith(
                                          fontSize: 11,
                                          color: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.color,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StandingsPodium extends StatelessWidget {
  const _StandingsPodium({
    required this.entries,
    required this.showStars,
    required this.onTapPlayer,
  });

  final List<LeaderboardEntry> entries;
  final bool showStars;
  final void Function(String playerId) onTapPlayer;

  @override
  Widget build(BuildContext context) {
    final first = entries[0];
    final second = entries.length > 1 ? entries[1] : null;
    final third = entries.length > 2 ? entries[2] : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CourtAccentBar(height: 3),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (second != null)
                    Expanded(
                      child: _PodiumColumn(
                        entry: second,
                        rank: 2,
                        medalColor: const Color(0xFFCBD5E1),
                        pedestalHeight: 54,
                        showStars: showStars,
                        onTap: () => onTapPlayer(second.playerId),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PodiumColumn(
                      entry: first,
                      rank: 1,
                      medalColor: AppColors.accentGold,
                      pedestalHeight: 72,
                      showStars: showStars,
                      onTap: () => onTapPlayer(first.playerId),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (third != null)
                    Expanded(
                      child: _PodiumColumn(
                        entry: third,
                        rank: 3,
                        medalColor: const Color(0xFFD97706),
                        pedestalHeight: 44,
                        showStars: showStars,
                        onTap: () => onTapPlayer(third.playerId),
                      ),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PodiumColumn extends StatelessWidget {
  const _PodiumColumn({
    required this.entry,
    required this.rank,
    required this.medalColor,
    required this.pedestalHeight,
    required this.showStars,
    required this.onTap,
  });

  final LeaderboardEntry entry;
  final int rank;
  final Color medalColor;
  final double pedestalHeight;
  final bool showStars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stars = StarRatingHelper.starsFromElo(entry.rating);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rank == 1)
            Icon(Icons.emoji_events_rounded, color: medalColor, size: 22),
          const SizedBox(height: 2),
          CircleAvatar(
            radius: rank == 1 ? 22 : 18,
            backgroundColor: medalColor.withValues(alpha: 0.22),
            child: Text(
              entry.displayName.isNotEmpty
                  ? entry.displayName[0].toUpperCase()
                  : '?',
              style: TextStyle(
                color: medalColor,
                fontWeight: FontWeight.w900,
                fontSize: rank == 1 ? 16 : 14,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            entry.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            showStars
                ? '★ ${stars.toStringAsFixed(1)}'
                : '${entry.wins}W–${entry.losses}L',
            style: AppTextStyles.tabular.copyWith(
              color: medalColor,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: pedestalHeight,
            width: double.infinity,
            decoration: BoxDecoration(
              color: medalColor.withValues(alpha: rank == 1 ? 0.24 : 0.14),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(10)),
              border: Border.all(
                color: medalColor.withValues(alpha: 0.45),
              ),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '#$rank',
                  style: AppTextStyles.tabular.copyWith(
                    color: medalColor,
                    fontWeight: FontWeight.w900,
                    fontSize: rank == 1 ? 18 : 15,
                  ),
                ),
                Text(
                  '${entry.winPercentage.toStringAsFixed(0)}%',
                  style: AppTextStyles.tabular.copyWith(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
