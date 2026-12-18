import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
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
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final activeSessionId =
        ref.watch(activeSessionProvider).value?.session?.id;
    final effectivePeriod =
        (_period == 'session' && activeSessionId == null) ? 'all_time' : _period;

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
              future: ref.read(rankingsRepositoryProvider).fetchLeaderboard(
                    format: _format,
                    period: effectivePeriod,
                    sessionId:
                        effectivePeriod == 'session' ? activeSessionId : null,
                    minMatches: 0,
                  ),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const LoadingStateView(
                      message: 'Loading standings...');
                }
                if (snap.hasError) {
                  return ErrorStateView(
                    message: snap.error.toString(),
                    onRetry: () => setState(() {}),
                  );
                }

                var list = (snap.data ?? []).where((e) {
                  if (_search.isEmpty) return true;
                  return e.displayName.toLowerCase().contains(_search);
                }).toList();

                // Sort by Wins, then Win %, then Games Played (pure game standings)
                list.sort((a, b) {
                  final w = b.wins.compareTo(a.wins);
                  if (w != 0) return w;
                  final wp = b.winPercentage.compareTo(a.winPercentage);
                  if (wp != 0) return wp;
                  return b.matchesPlayed.compareTo(a.matchesPlayed);
                });

                if (list.isEmpty) {
                  return const EmptyStateView(
                    icon: Icons.leaderboard_outlined,
                    title: 'No standings yet',
                    subtitle: 'Finish a game to see everyone’s standings here.',
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final e = list[idx];
                    final rank = idx + 1;
                    final rankColor = switch (rank) {
                      1 => AppColors.accentGold,
                      2 => const Color(0xFF94A3B8),
                      3 => const Color(0xFFB45309),
                      _ => Theme.of(context).colorScheme.outline,
                    };
                    return Card(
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.displayName,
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
                                          style: AppTextStyles.tabular.copyWith(
                                            fontSize: 12,
                                            color: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.color,
                                          ),
                                        ),
                                        if (e.recentForm.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          ...e.recentForm.split('').map((c) =>
                                              Container(
                                                width: 15,
                                                height: 15,
                                                margin: const EdgeInsets.only(
                                                    right: 2),
                                                decoration: BoxDecoration(
                                                  color: (c == 'W'
                                                          ? AppColors.success
                                                          : AppColors.error)
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  c,
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    color: c == 'W'
                                                        ? AppColors.success
                                                        : AppColors.error,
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
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
