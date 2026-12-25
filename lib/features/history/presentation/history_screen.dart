import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/export_service.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/matches/data/matches_repository.dart';
import 'package:sheeshaball/features/matches/presentation/score_entry_sheet.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  Future<List<MatchRecord>>? _future;
  String _search = '';
  String _formatFilter = 'all'; // all | doubles | singles

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(matchesRepositoryProvider).fetchMatchHistory();
  }

  String _dateSectionLabel(DateTime? dt) {
    if (dt == null) return 'Earlier';
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final matchDay = DateTime(local.year, local.month, local.day);
    final diff = today.difference(matchDay).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return AppConstants.formatLocalDate(dt);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Match History'),
        actions: [
          IconButton(
            tooltip: 'Export CSV / JSON',
            icon: const Icon(Icons.download_outlined),
            onPressed: () => _exportData(context),
          ),
        ],
      ),
      body: FutureBuilder<List<MatchRecord>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const LoadingStateView(message: 'Loading match history...');
          }
          if (snap.hasError) {
            return ErrorStateView(
              message: snap.error.toString(),
              onRetry: () => setState(_reload),
            );
          }

          final matches = snap.data ?? [];
          if (matches.isEmpty) {
            return const EmptyStateView(
              icon: Icons.history,
              title: 'No completed matches yet',
              subtitle: 'Completed, walkover, and cancelled matches appear here.',
            );
          }

          final filtered = matches.where((m) {
            if (_formatFilter != 'all' && m.format != _formatFilter) {
              return false;
            }
            if (_search.isNotEmpty) {
              final hay = '${m.teamALabel} ${m.teamBLabel}'.toLowerCase();
              if (!hay.contains(_search)) return false;
            }
            return true;
          }).toList();

          // Build grouped date rows
          final grouped = <Object>[];
          String? lastHeader;
          for (final m in filtered) {
            final header = _dateSectionLabel(m.completedAt ?? m.startedAt);
            if (header != lastHeader) {
              grouped.add(header);
              lastHeader = header;
            }
            grouped.add(m);
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search by player name...',
                        prefixIcon: Icon(Icons.search, size: 20),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          setState(() => _search = v.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text('All (${matches.length})'),
                            selected: _formatFilter == 'all',
                            onSelected: (_) =>
                                setState(() => _formatFilter = 'all'),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Doubles'),
                            selected: _formatFilter == 'doubles',
                            onSelected: (_) =>
                                setState(() => _formatFilter = 'doubles'),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Singles'),
                            selected: _formatFilter == 'singles',
                            onSelected: (_) =>
                                setState(() => _formatFilter = 'singles'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyStateView(
                        icon: Icons.search_off_outlined,
                        title: 'No matching games',
                        subtitle: 'Try another player name or format filter.',
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          setState(_reload);
                          await _future;
                        },
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                          itemCount: grouped.length,
                          itemBuilder: (context, idx) {
                            final item = grouped[idx];
                            if (item is String) {
                              return Padding(
                                padding: EdgeInsets.only(
                                  top: idx == 0 ? 2 : 14,
                                  bottom: 8,
                                ),
                                child: Text(
                                  item,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                ),
                              );
                            }
                            final m = item as MatchRecord;
                            final isCompleted = m.status == 'completed';
                            final aWon = m.winnerSide == 'A';
                            final bWon = m.winnerSide == 'B';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    m.teamALabel,
                                                    style: TextStyle(
                                                      fontWeight: aWon
                                                          ? FontWeight.w800
                                                          : FontWeight.w500,
                                                      color: aWon
                                                          ? AppColors.success
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 6),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: Theme.of(context)
                                                                .brightness ==
                                                            Brightness.dark
                                                        ? AppColors
                                                            .surfaceElevatedDark
                                                        : AppColors
                                                            .surfaceSubtleLight,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(
                                                    '${m.teamAScore} – ${m.teamBScore}',
                                                    style: AppTextStyles.tabular
                                                        .copyWith(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    m.teamBLabel,
                                                    textAlign: TextAlign.end,
                                                    style: TextStyle(
                                                      fontWeight: bWon
                                                          ? FontWeight.w800
                                                          : FontWeight.w500,
                                                      color: bWon
                                                          ? AppColors.success
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${m.format.toUpperCase()} • ${m.isRanked ? 'Ranked' : 'Casual'} • ${m.completedAt != null ? AppConstants.formatManilaTime(m.completedAt!) : m.status.toUpperCase()}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (isCompleted)
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Correct Result',
                                          icon: const Icon(Icons.edit_outlined,
                                              size: 19),
                                          onPressed: () =>
                                              _correctResult(context, m),
                                        )
                                      else
                                        StatusBadge(
                                          label: m.status.toUpperCase(),
                                          color: AppColors.warning,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _correctResult(BuildContext context, MatchRecord m) async {
    final updated = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => ScoreEntrySheet(
        match: m,
        isCorrection: true,
        onCompleted: (games, _, __, ___, ____) async {
          await ref.read(matchesRepositoryProvider).correctMatchResult(
                matchId: m.id,
                games: games,
              );
        },
      ),
    );
    if (updated == true && mounted) {
      ref.invalidate(playersProvider);
      setState(_reload);
    }
  }

  Future<void> _exportData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final matches = await (_future ?? Future.value(<MatchRecord>[]));
      if (matches.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('No matches to export yet.')),
        );
        return;
      }
      final players = ref.read(playersProvider).value ?? [];
      await ExportService.shareMatchHistoryCsv(matches: matches, players: players);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }
}
