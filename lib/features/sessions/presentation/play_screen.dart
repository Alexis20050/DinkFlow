import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/matches/presentation/score_entry_sheet.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/court_board_screen.dart';
import 'package:sheeshaball/features/sessions/presentation/create_session_sheet.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

class PlayScreen extends ConsumerStatefulWidget {
  const PlayScreen({super.key});

  @override
  ConsumerState<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends ConsumerState<PlayScreen> {
  MatchmakingResult? _preview;
  MatchmakingMode? _modeOverride;
  int _regenCounter = 0;
  ({int proposalIndex, bool isTeamA, int playerIndex})? _swapSource;
  Object? _upNextCacheKey;
  List<SessionPlayer> _cachedUpNext = const [];

  List<SessionPlayer> _getUpNext(
    PlayingSession session,
    List<SessionPlayer> sessionPlayers,
    List<MatchRecord> matches,
  ) {
    final key = (
      session.id,
      sessionPlayers.length,
      matches.length,
      _modeOverride ?? session.matchmakingMode,
      Object.hashAll(sessionPlayers.map((p) => (p.playerId, p.status, p.gamesPlayed, p.waitingSince))),
    );
    if (_upNextCacheKey != key) {
      _upNextCacheKey = key;
      _cachedUpNext = const MatchmakingEngine().previewUpNext(
        session: session,
        sessionPlayers: sessionPlayers,
        sessionMatches: matches,
        modeOverride: _modeOverride,
      );
    }
    return _cachedUpNext;
  }

  void _generatePreview() {
    setState(() {
      _regenCounter++;
      _swapSource = null;
      _preview = ref.read(activeSessionProvider.notifier).generateProposals(
            modeOverride: _modeOverride,
            seed: DateTime.now().millisecondsSinceEpoch + _regenCounter,
          );
    });
  }

  void _handlePreviewPlayerTap(int proposalIdx, bool isTeamA, int playerIdx) {
    if (_preview == null) return;
    final src = _swapSource;
    if (src == null) {
      setState(() => _swapSource = (
            proposalIndex: proposalIdx,
            isTeamA: isTeamA,
            playerIndex: playerIdx,
          ));
      return;
    }
    if (src.proposalIndex == proposalIdx &&
        src.isTeamA == isTeamA &&
        src.playerIndex == playerIdx) {
      setState(() => _swapSource = null);
      return;
    }

    final list = List<ProposedMatch>.from(_preview!.proposals);
    final p1 = list[src.proposalIndex];
    final p2 = list[proposalIdx];

    final team1 = List<SessionPlayer>.from(src.isTeamA ? p1.teamA : p1.teamB);
    final sp1 = team1[src.playerIndex];

    if (src.proposalIndex == proposalIdx && src.isTeamA == isTeamA) {
      team1[src.playerIndex] = team1[playerIdx];
      team1[playerIdx] = sp1;
      list[proposalIdx] = src.isTeamA
          ? p1.copyWith(teamA: team1)
          : p1.copyWith(teamB: team1);
    } else if (src.proposalIndex == proposalIdx) {
      final team2 = List<SessionPlayer>.from(isTeamA ? p1.teamA : p1.teamB);
      final sp2 = team2[playerIdx];
      team1[src.playerIndex] = sp2;
      team2[playerIdx] = sp1;
      list[proposalIdx] = src.isTeamA
          ? p1.copyWith(teamA: team1, teamB: team2)
          : p1.copyWith(teamA: team2, teamB: team1);
    } else {
      final team2 = List<SessionPlayer>.from(isTeamA ? p2.teamA : p2.teamB);
      final sp2 = team2[playerIdx];
      team1[src.playerIndex] = sp2;
      team2[playerIdx] = sp1;
      list[src.proposalIndex] = src.isTeamA
          ? p1.copyWith(teamA: team1)
          : p1.copyWith(teamB: team1);
      list[proposalIdx] =
          isTeamA ? p2.copyWith(teamA: team2) : p2.copyWith(teamB: team2);
    }

    setState(() {
      _preview = MatchmakingResult(
        proposals: list,
        waitingQueue: _preview!.waitingQueue,
        warning: _preview!.warning,
      );
      _swapSource = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(activeSessionProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Session'),
        actions: [
          if (sessionAsync.value?.session != null) ...[
            IconButton(
              tooltip: 'Live Court Board',
              icon: const Icon(Icons.tv_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CourtBoardScreen(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Add Player to Session',
              icon: const Icon(Icons.person_add_outlined),
              onPressed: () => _openAddPlayerSheet(context),
            ),
            IconButton(
              tooltip: 'Configure Courts',
              icon: const Icon(Icons.grid_view_outlined),
              onPressed: () => _openCourtsSheet(context),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'end') _confirmEndSession(context);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'end', child: Text('End Session')),
              ],
            ),
          ],
        ],
      ),
      body: sessionAsync.when(
        loading: () => const LoadingStateView(message: 'Loading live session...'),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.read(activeSessionProvider.notifier).refresh(),
        ),
        data: (data) {
          final session = data.session;
          if (session == null) {
            return EmptyStateView(
              icon: Icons.sports_tennis_outlined,
              title: 'No Active Session',
              subtitle: 'Start a session to manage courts and generate matchups.',
              action: FilledButton.icon(
                onPressed: () => showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const CreateSessionSheet(),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Start New Session'),
              ),
            );
          }

          final matchById = {for (final m in data.matches) m.id: m};
          final availCount = data.availableCourts.length;
          final totalCourts = data.courts.length;

          return RefreshIndicator(
            onRefresh: () => ref.read(activeSessionProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Session Summary Header
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    color: AppColors.primaryNavy,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CourtAccentBar(height: 3),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      session.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (availCount > 0
                                              ? AppColors.success
                                              : AppColors.warning)
                                          .withValues(alpha: 0.25),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '$availCount/$totalCourts Free',
                                      style: AppTextStyles.tabular.copyWith(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${session.format.toUpperCase()} • ${session.category.label} • To ${session.targetScore} • ${data.eligiblePlayers.length} Ready',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Courts Grid/List
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Courts',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          ref.read(activeSessionProvider.notifier).addCourt(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Court'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...data.courts.map((court) {
                  final activeMatch = court.currentMatchId != null
                      ? matchById[court.currentMatchId]
                      : null;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CourtCard(
                      court: court,
                      match: activeMatch,
                      onStartMatch: activeMatch != null &&
                              activeMatch.status == 'reserved'
                          ? () => ref
                              .read(activeSessionProvider.notifier)
                              .startMatch(activeMatch.id)
                          : null,
                      onRecordScore: activeMatch != null
                          ? () => _openScoreSheet(context, activeMatch)
                          : null,
                      onCancelMatch: activeMatch != null
                          ? () => _cancelMatch(activeMatch)
                          : null,
                      onToggleUnavailable: !court.isOccupied
                          ? () => ref
                              .read(activeSessionProvider.notifier)
                              .toggleCourtAvailability(court)
                          : null,
                    ),
                  );
                }),
                const SizedBox(height: 14),

                // Matchmaking Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Matchmaking',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: () => _openManualMatchSheet(context, data),
                          child: const Text('Manual'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _generatePreview,
                          icon: const Icon(Icons.auto_awesome, size: 18),
                          label: Text(_preview == null ? 'Generate' : 'Regenerate'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      MatchmakingMode.rotatingDoubles,
                      MatchmakingMode.paddleStack,
                      MatchmakingMode.winnersStay,
                      MatchmakingMode.kingOfCourt,
                      MatchmakingMode.balanced,
                      MatchmakingMode.random,
                    ].map((m) {
                      final selected =
                          (_modeOverride ?? session.matchmakingMode) == m;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(m.label),
                          selected: selected,
                          onSelected: (_) {
                            setState(() => _modeOverride = m);
                            _generatePreview();
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Builder(
                  builder: (context) {
                    final upNext = _getUpNext(
                      session,
                      data.sessionPlayers,
                      data.matches,
                    );
                    if (upNext.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.queue_play_next_outlined,
                                size: 18,
                                color: AppColors.courtTeal,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'On Deck: ${upNext.map((p) => p.player.shortName).join(', ')}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (_preview != null) ...[
                  const SizedBox(height: 10),
                  if (_preview!.warning != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _preview!.warning!,
                          style: const TextStyle(color: AppColors.warning),
                        ),
                      ),
                    ),
                  ..._preview!.proposals.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final p = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Suggested • ${p.court.name}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  StatusBadge(
                                    label: session.category.label,
                                    color: AppColors.primaryNavy,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ...p.teamA.asMap().entries.map((e) {
                                    final isSel = _swapSource?.proposalIndex ==
                                            idx &&
                                        _swapSource?.isTeamA == true &&
                                        _swapSource?.playerIndex == e.key;
                                    return ActionChip(
                                      label: Text(
                                          '${e.value.player.shortName} (${e.value.player.gender.dbValue})'),
                                      backgroundColor: isSel
                                          ? AppColors.accentGold
                                              .withValues(alpha: 0.35)
                                          : null,
                                      onPressed: () =>
                                          _handlePreviewPlayerTap(
                                              idx, true, e.key),
                                    );
                                  }),
                                  Text(
                                    'vs',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  ...p.teamB.asMap().entries.map((e) {
                                    final isSel = _swapSource?.proposalIndex ==
                                            idx &&
                                        _swapSource?.isTeamA == false &&
                                        _swapSource?.playerIndex == e.key;
                                    return ActionChip(
                                      label: Text(
                                          '${e.value.player.shortName} (${e.value.player.gender.dbValue})'),
                                      backgroundColor: isSel
                                          ? AppColors.accentGold
                                              .withValues(alpha: 0.35)
                                          : null,
                                      onPressed: () =>
                                          _handlePreviewPlayerTap(
                                              idx, false, e.key),
                                    );
                                  }),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _swapSource != null
                                        ? 'Tap another player to swap'
                                        : 'Tap any player to swap',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  FilledButton(
                                    onPressed: () async {
                                      await ref
                                          .read(activeSessionProvider.notifier)
                                          .assignProposal(p);
                                      if (mounted) {
                                        setState(() => _preview = null);
                                      }
                                    },
                                    child: const Text('Assign & Start'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  if (_preview!.proposals.length > 1)
                    FilledButton.icon(
                      onPressed: () async {
                        await ref
                            .read(activeSessionProvider.notifier)
                            .assignAllProposals(_preview!.proposals);
                        if (mounted) setState(() => _preview = null);
                      },
                      icon: const Icon(Icons.playlist_add_check),
                      label: Text(
                          'Start All ${_preview!.proposals.length} Suggested Matches'),
                    ),
                ],
                const SizedBox(height: 18),

                // Waiting & Attendance Queue
                Text(
                  'Players in Session (${data.sessionPlayers.length})',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                ...data.sessionPlayers.map((sp) {
                  final color = switch (sp.status) {
                    SessionAttendanceStatus.available => AppColors.success,
                    SessionAttendanceStatus.waiting => AppColors.success,
                    SessionAttendanceStatus.playing => AppColors.primaryNavy,
                    SessionAttendanceStatus.resting => AppColors.warning,
                    SessionAttendanceStatus.leftSession => AppColors.error,
                  };
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Card(
                      child: ListTile(
                        dense: true,
                        title: Text(
                          sp.player.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Games: ${sp.gamesPlayed} • ${sp.player.gender.label}',
                        ),
                        trailing: sp.status == SessionAttendanceStatus.playing
                            ? StatusBadge(label: sp.status.label, color: color)
                            : PopupMenuButton<SessionAttendanceStatus>(
                                onSelected: (next) => ref
                                    .read(activeSessionProvider.notifier)
                                    .setPlayerStatus(sp.playerId, next),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: SessionAttendanceStatus.available,
                                    child: Text('Available'),
                                  ),
                                  PopupMenuItem(
                                    value: SessionAttendanceStatus.resting,
                                    child: Text('Resting'),
                                  ),
                                  PopupMenuItem(
                                    value: SessionAttendanceStatus.leftSession,
                                    child: Text('Left Session'),
                                  ),
                                ],
                                child: StatusBadge(
                                  label: '${sp.status.label} ▾',
                                  color: color,
                                ),
                              ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openScoreSheet(BuildContext context, MatchRecord match) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScoreEntrySheet(match: match),
    );
  }

  Future<void> _cancelMatch(MatchRecord match) async {
    try {
      await ref
          .read(activeSessionProvider.notifier)
          .cancelMatch(match.id, reason: 'Cancelled by organizer');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openAddPlayerSheet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    var gender = PlayerGender.male;
    var adding = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final allPlayers = (ref.read(playersProvider).value ?? [])
              .where((p) => !p.isArchived);
          final existingIds =
              (ref.read(activeSessionProvider).value?.sessionPlayers ?? [])
                  .where((sp) =>
                      sp.status != SessionAttendanceStatus.leftSession)
                  .map((sp) => sp.playerId)
                  .toSet();
          final candidates =
              allPlayers.where((p) => !existingIds.contains(p.id)).toList();

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Add Friend to Queue',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            hintText: 'New friend name...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ToggleButtons(
                        isSelected: [
                          gender == PlayerGender.male,
                          gender == PlayerGender.female,
                        ],
                        onPressed: (i) => setLocal(() => gender =
                            i == 0 ? PlayerGender.male : PlayerGender.female),
                        borderRadius: BorderRadius.circular(8),
                        constraints:
                            const BoxConstraints(minHeight: 40, minWidth: 36),
                        children: const [
                          Text('M',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          Text('F',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                        ],
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: adding
                            ? null
                            : () async {
                                final n = nameCtrl.text.trim();
                                if (n.isEmpty) return;
                                setLocal(() => adding = true);
                                try {
                                  final created = await ref
                                      .read(playersProvider.notifier)
                                      .addPlayer(fullName: n, gender: gender);
                                  await ref
                                      .read(activeSessionProvider.notifier)
                                      .addPlayer(created.id);
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                } finally {
                                  if (ctx.mounted) {
                                    setLocal(() => adding = false);
                                  }
                                }
                              },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: Text(adding ? '...' : 'Add'),
                      ),
                    ],
                  ),
                  if (candidates.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Or tap existing friend:',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    ...candidates.map((p) => ListTile(
                          dense: true,
                          title: Text('${p.displayName} (${p.gender.dbValue})'),
                          trailing: const Icon(Icons.add_circle_outline),
                          onTap: () async {
                            await ref
                                .read(activeSessionProvider.notifier)
                                .addPlayer(p.id);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                        )),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCourtsSheet(BuildContext context) async {
    final courts = ref.read(activeSessionProvider).value?.courts ?? [];
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Court Configuration',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              FilledButton.icon(
                onPressed: () async {
                  await ref.read(activeSessionProvider.notifier).addCourt();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...courts.map((c) => ListTile(
                title: Text(c.name),
                subtitle: Text(c.status.label),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: c.isOccupied
                      ? null
                      : () async {
                          await ref
                              .read(activeSessionProvider.notifier)
                              .removeCourt(c);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                ),
              )),
        ],
      ),
    );
  }

  Future<void> _openManualMatchSheet(
    BuildContext context,
    SessionStateData data,
  ) async {
    final session = data.session!;
    final neededPerTeam = session.format == 'singles' ? 1 : 2;
    Court? selectedCourt = data.availableCourts.firstOrNull;
    final teamA = <SessionPlayer>[];
    final teamB = <SessionPlayer>[];
    String? err;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final eligible = data.eligiblePlayers;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Manual Match Assignment',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<Court>(
                    initialValue: selectedCourt,
                    decoration: const InputDecoration(labelText: 'Court'),
                    items: data.availableCourts
                        .map((c) => DropdownMenuItem(value: c, child: Text(c.name)))
                        .toList(),
                    onChanged: (c) => setLocal(() => selectedCourt = c),
                  ),
                  const SizedBox(height: 10),
                  Text('Team A (${teamA.length}/$neededPerTeam)',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Wrap(
                    spacing: 6,
                    children: eligible.map((sp) {
                      final inA = teamA.contains(sp);
                      final inB = teamB.contains(sp);
                      return FilterChip(
                        label: Text(sp.player.shortName),
                        selected: inA,
                        onSelected: inB
                            ? null
                            : (v) {
                                setLocal(() {
                                  if (v && teamA.length < neededPerTeam) {
                                    teamA.add(sp);
                                  } else {
                                    teamA.remove(sp);
                                  }
                                });
                              },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Text('Team B (${teamB.length}/$neededPerTeam)',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Wrap(
                    spacing: 6,
                    children: eligible.map((sp) {
                      final inA = teamA.contains(sp);
                      final inB = teamB.contains(sp);
                      return FilterChip(
                        label: Text(sp.player.shortName),
                        selected: inB,
                        onSelected: inA
                            ? null
                            : (v) {
                                setLocal(() {
                                  if (v && teamB.length < neededPerTeam) {
                                    teamB.add(sp);
                                  } else {
                                    teamB.remove(sp);
                                  }
                                });
                              },
                      );
                    }).toList(),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: const TextStyle(color: AppColors.error)),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () async {
                      if (selectedCourt == null) {
                        setLocal(() => err = 'Select an available court.');
                        return;
                      }
                      final validation = const MatchmakingEngine()
                          .validateManualAssignment(
                        format: session.format,
                        court: selectedCourt!,
                        teamA: teamA,
                        teamB: teamB,
                        activeMatches: data.activeMatches,
                      );
                      if (validation != null) {
                        setLocal(() => err = validation);
                        return;
                      }
                      await ref
                          .read(activeSessionProvider.notifier)
                          .assignProposal(ProposedMatch(
                            court: selectedCourt!,
                            format: session.format,
                            teamA: teamA,
                            teamB: teamB,
                            teamAAvgRating: 0,
                            teamBAvgRating: 0,
                          ));
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text('Assign & Start Match'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmEndSession(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(activeSessionProvider.notifier).endSession();
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }
}

class _CourtCard extends StatelessWidget {
  const _CourtCard({
    required this.court,
    this.match,
    this.onStartMatch,
    this.onRecordScore,
    this.onCancelMatch,
    this.onToggleUnavailable,
  });

  final Court court;
  final MatchRecord? match;
  final VoidCallback? onStartMatch;
  final VoidCallback? onRecordScore;
  final VoidCallback? onCancelMatch;
  final VoidCallback? onToggleUnavailable;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (court.status) {
      CourtStatus.available => AppColors.success,
      CourtStatus.reserved => AppColors.warning,
      CourtStatus.inProgress => AppColors.primaryNavy,
      CourtStatus.unavailable => AppColors.error,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: statusColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          court.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: court.status.label,
                          color: statusColor,
                        ),
                        const Spacer(),
                        if (match?.startedAt != null)
                          Text(
                            AppConstants.formatManilaTime(match!.startedAt!),
                            style: AppTextStyles.tabular.copyWith(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.outline,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (onToggleUnavailable != null)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: court.status == CourtStatus.unavailable
                                ? 'Mark Available'
                                : 'Mark Unavailable',
                            icon: Icon(
                              court.status == CourtStatus.unavailable
                                  ? Icons.check_circle_outline
                                  : Icons.block,
                              size: 19,
                            ),
                            onPressed: onToggleUnavailable,
                          ),
                      ],
                    ),
                    if (match != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.surfaceElevatedDark
                              : AppColors.surfaceSubtleLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    match!.teamALabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 2),
                                    child: Text(
                                      'VS',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textMutedLight,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    match!.teamBLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (onStartMatch != null)
                              FilledButton(
                                onPressed: onStartMatch,
                                child: const Text('Start'),
                              )
                            else if (onRecordScore != null)
                              FilledButton.icon(
                                onPressed: onRecordScore,
                                icon: const Icon(Icons.scoreboard_outlined,
                                    size: 18),
                                label: const Text('Score'),
                              ),
                            if (onCancelMatch != null) ...[
                              const SizedBox(width: 4),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Cancel Match',
                                icon: const Icon(Icons.close,
                                    color: AppColors.error, size: 20),
                                onPressed: onCancelMatch,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 6),
                      Text(
                        court.status == CourtStatus.unavailable
                            ? 'Court is marked unavailable.'
                            : 'Open court — ready for next matchup.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
