import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/tournament_generator.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/matches/data/matches_repository.dart';
import 'package:sheeshaball/features/matches/presentation/score_entry_sheet.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/tournaments/data/tournaments_repository.dart';
import 'package:sheeshaball/features/tournaments/domain/tournament_models.dart';

class TournamentDetailScreen extends ConsumerStatefulWidget {
  const TournamentDetailScreen({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  ConsumerState<TournamentDetailScreen> createState() =>
      _TournamentDetailScreenState();
}

class _TournamentDetailScreenState
    extends ConsumerState<TournamentDetailScreen> {
  Future<TournamentDetailData>? _future;
  String _bracketSideFilter = 'all'; // all | winners | losers | finals

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref
        .read(tournamentsRepositoryProvider)
        .fetchTournamentDetail(widget.tournamentId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tournament')),
      body: FutureBuilder<TournamentDetailData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const LoadingStateView(message: 'Loading bracket...');
          }
          if (snap.hasError) {
            return ErrorStateView(
              message: snap.error.toString(),
              onRetry: () => setState(_reload),
            );
          }
          final data = snap.data!;
          final t = data.tournament;
          final champion = t.championTeamId != null
              ? data.teams[t.championTeamId]
              : null;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${t.format.replaceAll('_', ' ').toUpperCase()} • To ${t.targetScore}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (champion != null) ...[
                                const SizedBox(height: 6),
                                StatusBadge(
                                  label: 'Champion: ${champion.name}',
                                  color: AppColors.success,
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
              if (t.format == 'double_elimination')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ('all', 'All Brackets'),
                        ('winners', 'Winners'),
                        ('losers', 'Losers'),
                        ('finals', 'Grand Finals'),
                      ].map((item) {
                        final selected = _bracketSideFilter == item.$1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(item.$2),
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _bracketSideFilter = item.$1),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              Expanded(
                child: switch (t.format) {
                  'round_robin' || 'rotating_round_robin' => _RoundRobinView(
                      data: data,
                      onTapNode: (n) => _handleNodeTap(data, n),
                    ),
                  'king_of_court' => _KingOfCourtView(data: data),
                  _ => _SingleEliminationBracketView(
                      data: data,
                      bracketSideFilter: t.format == 'double_elimination'
                          ? _bracketSideFilter
                          : 'all',
                      onTapNode: (n) => _handleNodeTap(data, n),
                    ),
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleNodeTap(
    TournamentDetailData data,
    BracketEntryNode node,
  ) async {
    if (node.isBye || node.teamAId == null || node.teamBId == null) return;
    final teamA = data.teams[node.teamAId];
    final teamB = data.teams[node.teamBId];
    if (teamA == null || teamB == null) return;

    final repo = ref.read(tournamentsRepositoryProvider);
    final matchId = await repo.ensureMatchForBracketNode(
      tournament: data.tournament,
      node: node,
      teamA: teamA,
      teamB: teamB,
    );

    if (!mounted) return;
    final isCorrection = node.matchStatus == 'completed';
    final syntheticMatch = MatchRecord(
      id: matchId,
      tournamentId: data.tournament.id,
      format: data.tournament.matchFormat,
      isRanked: data.tournament.isRanked,
      status: node.matchStatus ?? 'in_progress',
      targetScore: data.tournament.targetScore,
      winByTwo: data.tournament.winByTwo,
      scoreCap: data.tournament.scoreCap,
      bestOf: data.tournament.bestOf,
      teamAScore: node.teamAScore ?? 0,
      teamBScore: node.teamBScore ?? 0,
      teamAPlayers: [
        Player(
          id: teamA.playerIds.first,
          fullName: teamA.name,
          initialSkillLevel: SkillLevel.intermediate,
          isArchived: false,
          registeredAt: DateTime.now(),
        ),
      ],
      teamBPlayers: [
        Player(
          id: teamB.playerIds.first,
          fullName: teamB.name,
          initialSkillLevel: SkillLevel.intermediate,
          isArchived: false,
          registeredAt: DateTime.now(),
        ),
      ],
    );

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScoreEntrySheet(
        match: syntheticMatch,
        isCorrection: isCorrection,
        onCompleted: (games, status, winnerSide, walkoverCounts, idempKey) async {
          if (isCorrection) {
            await ref.read(matchesRepositoryProvider).correctMatchResult(
                  matchId: matchId,
                  games: games,
                );
          } else {
            await ref.read(matchesRepositoryProvider).completeMatch(
                  matchId: matchId,
                  games: games,
                  status: status,
                  winnerSide: winnerSide,
                  walkoverCountsForStats: walkoverCounts,
                  idempotencyKey: idempKey,
                );
          }
        },
      ),
    );

    if (ok == true && mounted) {
      setState(_reload);
    }
  }
}

class _SingleEliminationBracketView extends StatelessWidget {
  const _SingleEliminationBracketView({
    required this.data,
    required this.onTapNode,
    this.bracketSideFilter = 'all',
  });

  final TournamentDetailData data;
  final void Function(BracketEntryNode) onTapNode;
  final String bracketSideFilter;

  @override
  Widget build(BuildContext context) {
    final visibleEntries = bracketSideFilter == 'all'
        ? data.bracketEntries
        : data.bracketEntries
            .where((e) => e.bracketSide == bracketSideFilter)
            .toList();
    final rounds = visibleEntries
        .map((e) => e.roundNumber)
        .toSet()
        .toList()
      ..sort();
    final thirdPlaceNode = visibleEntries
        .where((e) => e.isThirdPlace)
        .firstOrNull;

    return InteractiveViewer(
      constrained: false,
      boundaryMargin: const EdgeInsets.all(40),
      minScale: 0.5,
      maxScale: 2.0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var rIdx = 0; rIdx < rounds.length; rIdx++) ...[
              Builder(builder: (context) {
                final r = rounds[rIdx];
                final nodes = visibleEntries
                    .where((e) => e.roundNumber == r && !e.isThirdPlace)
                    .toList();
                final sampleSide =
                    nodes.isNotEmpty ? nodes.first.bracketSide : 'winners';
                final isReset =
                    nodes.isNotEmpty && nodes.first.isBracketReset;
                final roundTitle = isReset
                    ? 'GF Reset'
                    : data.tournament.format == 'double_elimination'
                        ? (sampleSide == 'finals'
                            ? 'Grand Finals'
                            : '${sampleSide == 'losers' ? 'Losers' : 'Winners'} R$r')
                        : (r == rounds.last
                            ? 'Finals'
                            : (r == rounds.last - 1 && rounds.length >= 2)
                                ? 'Semifinals'
                                : (r == rounds.last - 2 && rounds.length >= 3)
                                    ? 'Quarterfinals'
                                    : 'Round $r');

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            roundTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 12),
                          ...nodes.map((node) => Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: _BracketMatchCard(
                                  node: node,
                                  teams: data.teams,
                                  onTap: () => onTapNode(node),
                                ),
                              )),
                          if (r == rounds.last && thirdPlaceNode != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              '3rd Place',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 8),
                            _BracketMatchCard(
                              node: thirdPlaceNode,
                              teams: data.teams,
                              onTap: () => onTapNode(thirdPlaceNode),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (rIdx < rounds.length - 1)
                      CustomPaint(
                        size: Size(28, (nodes.length * 88.0).clamp(90.0, 800.0)),
                        painter: _BracketConnectorPainter(
                          matchCount: nodes.length,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                  ],
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _BracketConnectorPainter extends CustomPainter {
  const _BracketConnectorPainter({
    required this.matchCount,
    required this.color,
  });

  final int matchCount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const topOffset = 34.0;
    const cardStep = 88.0;
    final midX = size.width / 2;

    for (var i = 0; i + 1 < matchCount; i += 2) {
      final y1 = topOffset + i * cardStep + 34;
      final y2 = topOffset + (i + 1) * cardStep + 34;
      final midY = (y1 + y2) / 2;

      final path = Path()
        ..moveTo(0, y1)
        ..lineTo(midX, y1)
        ..lineTo(midX, y2)
        ..lineTo(0, y2)
        ..moveTo(midX, midY)
        ..lineTo(size.width, midY);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BracketConnectorPainter oldDelegate) =>
      oldDelegate.matchCount != matchCount || oldDelegate.color != color;
}

class _BracketMatchCard extends StatelessWidget {
  const _BracketMatchCard({
    required this.node,
    required this.teams,
    required this.onTap,
  });

  final BracketEntryNode node;
  final Map<String, TournamentTeam> teams;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final nameA = node.teamAId != null
        ? (teams[node.teamAId]?.name ?? 'TBD')
        : (node.isBye ? 'BYE' : 'TBD');
    final nameB = node.teamBId != null
        ? (teams[node.teamBId]?.name ?? 'TBD')
        : (node.isBye ? 'BYE' : 'TBD');
    final aWon = node.winnerTeamId != null && node.winnerTeamId == node.teamAId;
    final bWon = node.winnerTeamId != null && node.winnerTeamId == node.teamBId;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: node.isBye ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BracketTeamRow(
                name: nameA,
                score: node.teamAScore,
                isWinner: aWon,
              ),
              const Divider(height: 10),
              _BracketTeamRow(
                name: nameB,
                score: node.teamBScore,
                isWinner: bWon,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BracketTeamRow extends StatelessWidget {
  const _BracketTeamRow({
    required this.name,
    this.score,
    required this.isWinner,
  });

  final String name;
  final int? score;
  final bool isWinner;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: isWinner ? FontWeight.w800 : FontWeight.w500,
              color: isWinner ? AppColors.success : null,
            ),
          ),
        ),
        if (score != null)
          Text(
            '$score',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isWinner ? AppColors.success : null,
            ),
          ),
      ],
    );
  }
}

class _RoundRobinView extends StatelessWidget {
  const _RoundRobinView({
    required this.data,
    required this.onTapNode,
  });

  final TournamentDetailData data;
  final void Function(BracketEntryNode) onTapNode;

  @override
  Widget build(BuildContext context) {
    final wins = <String, int>{};
    final losses = <String, int>{};
    final pf = <String, int>{};
    final pa = <String, int>{};
    final h2h = <String, String>{};

    for (final tId in data.teams.keys) {
      wins[tId] = 0;
      losses[tId] = 0;
      pf[tId] = 0;
      pa[tId] = 0;
    }

    for (final n in data.bracketEntries) {
      if (n.winnerTeamId != null && n.teamAId != null && n.teamBId != null) {
        final loserId =
            n.winnerTeamId == n.teamAId ? n.teamBId! : n.teamAId!;
        wins[n.winnerTeamId!] = (wins[n.winnerTeamId!] ?? 0) + 1;
        losses[loserId] = (losses[loserId] ?? 0) + 1;
        pf[n.teamAId!] = (pf[n.teamAId!] ?? 0) + (n.teamAScore ?? 0);
        pa[n.teamAId!] = (pa[n.teamAId!] ?? 0) + (n.teamBScore ?? 0);
        pf[n.teamBId!] = (pf[n.teamBId!] ?? 0) + (n.teamBScore ?? 0);
        pa[n.teamBId!] = (pa[n.teamBId!] ?? 0) + (n.teamAScore ?? 0);

        final pairKey = n.teamAId!.compareTo(n.teamBId!) <= 0
            ? '${n.teamAId}|${n.teamBId}'
            : '${n.teamBId}|${n.teamAId}';
        h2h[pairKey] = n.winnerTeamId!;
      }
    }

    final standings = const TournamentGenerator().sortRoundRobinStandings(
      data.teams.values
          .map((t) => RoundRobinStanding(
                teamId: t.id,
                name: t.name,
                wins: wins[t.id] ?? 0,
                losses: losses[t.id] ?? 0,
                pointsFor: pf[t.id] ?? 0,
                pointsAgainst: pa[t.id] ?? 0,
              ))
          .toList(),
      headToHeadWinnerByPair: h2h,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Standings',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: standings.asMap().entries.map((entry) {
              final s = entry.value;
              return ListTile(
                dense: true,
                leading: Text('#${entry.key + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                title: Text(s.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: Text(
                  '${s.wins}W-${s.losses}L  (${s.pointDiff >= 0 ? '+' : ''}${s.pointDiff})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Matchups',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        ...data.bracketEntries.map((n) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _BracketMatchCard(
                node: n,
                teams: data.teams,
                onTap: () => onTapNode(n),
              ),
            )),
      ],
    );
  }
}

class _KingOfCourtView extends StatefulWidget {
  const _KingOfCourtView({required this.data});

  final TournamentDetailData data;

  @override
  State<_KingOfCourtView> createState() => _KingOfCourtViewState();
}

class _KingOfCourtViewState extends State<_KingOfCourtView> {
  late KingOfCourtState _state;
  int _courtCount = 1;

  @override
  void initState() {
    super.initState();
    final teamIds = widget.data.teams.keys.toList();
    _courtCount = (teamIds.length ~/ 2).clamp(1, 3);
    _state = KingOfCourtState.initial(
      teamIds: teamIds,
      courtCount: _courtCount,
    );
  }

  void _rebuildForCourts(int count) {
    final teamIds = widget.data.teams.keys.toList();
    setState(() {
      _courtCount = count;
      _state = KingOfCourtState.initial(
        teamIds: teamIds,
        courtCount: count,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final sortedStandings = _state.winsByTeam.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Active Courts',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            DropdownButton<int>(
              value: _courtCount,
              items: [1, 2, 3, 4]
                  .where((c) => c * 2 <= widget.data.teams.length)
                  .map((c) => DropdownMenuItem(value: c, child: Text('$c Court(s)')))
                  .toList(),
              onChanged: (v) {
                if (v != null) _rebuildForCourts(v);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._state.courtAssignments.asMap().entries.map((entry) {
          final idx = entry.key;
          final pair = entry.value;
          final label = idx == 0 ? 'Court 1 (King Court)' : 'Court ${idx + 1}';
          if (pair == null) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  title: Text(label),
                  subtitle: const Text('Waiting for challengers'),
                ),
              ),
            );
          }
          final nameA = widget.data.teams[pair.$1]?.name ?? 'Team A';
          final nameB = widget.data.teams[pair.$2]?.name ?? 'Team B';
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text('$nameA  vs  $nameB',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setState(() {
                              _state = _state.recordResult(
                                courtIndex: idx,
                                winnerSide: 'A',
                              );
                            }),
                            child: Text('$nameA Won'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setState(() {
                              _state = _state.recordResult(
                                courtIndex: idx,
                                winnerSide: 'B',
                              );
                            }),
                            child: Text('$nameB Won'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 12),
        Text(
          'Waiting Queue (${_state.waitingQueue.length})',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        if (_state.waitingQueue.isEmpty)
          const Text('No teams waiting.')
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _state.waitingQueue
                .map((id) => Chip(
                      label: Text(widget.data.teams[id]?.name ?? id),
                    ))
                .toList(),
          ),
        const SizedBox(height: 16),
        Text(
          'King Standings',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Card(
          child: Column(
            children: sortedStandings.asMap().entries.map((e) {
              final teamName = widget.data.teams[e.value.key]?.name ?? '';
              return ListTile(
                dense: true,
                leading: Text('#${e.key + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                title: Text(teamName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: Text('${e.value.value} wins',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
