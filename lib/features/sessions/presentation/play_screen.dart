import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/announcer_service.dart';
import 'package:sheeshaball/core/services/export_service.dart';
import 'package:sheeshaball/core/services/local_lan_server.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/matches/presentation/score_entry_sheet.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/court_board_screen.dart';
import 'package:sheeshaball/features/sessions/presentation/create_session_sheet.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';
import 'package:sheeshaball/features/sessions/presentation/session_recap_screen.dart';

class PlayScreen extends ConsumerStatefulWidget {
  const PlayScreen({super.key});

  @override
  ConsumerState<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends ConsumerState<PlayScreen> {
  MatchmakingResult? _manualPreview;
  MatchmakingMode? _modeOverride;
  int _regenCounter = 0;
  ({int proposalIndex, bool isTeamA, int playerIndex})? _swapSource;
  String? _duoLinkFirstPlayerId;
  int _mobileSection = 0; // 0 = All, 1 = Courts, 2 = Queue

  void _regeneratePreview() {
    setState(() {
      _regenCounter++;
      _swapSource = null;
      _manualPreview = ref
          .read(activeSessionProvider.notifier)
          .generateProposals(
            modeOverride: _modeOverride,
            seed: DateTime.now().millisecondsSinceEpoch + _regenCounter,
          );
    });
  }

  MatchmakingResult _effectivePreview(SessionStateData data) {
    if (_manualPreview != null) return _manualPreview!;
    final session = data.session;
    if (session == null) {
      return const MatchmakingResult(proposals: [], waitingQueue: []);
    }
    return const MatchmakingEngine().generate(
      session: session,
      courts: data.courts,
      sessionPlayers: data.sessionPlayers,
      sessionMatches: data.matches,
      modeOverride: _modeOverride,
      seed: 42 + _regenCounter,
    );
  }

  void _handlePreviewPlayerTap(
    MatchmakingResult activePreview,
    int proposalIdx,
    bool isTeamA,
    int playerIdx,
  ) {
    final src = _swapSource;
    if (src == null) {
      setState(() {
        _manualPreview = activePreview;
        _swapSource = (
          proposalIndex: proposalIdx,
          isTeamA: isTeamA,
          playerIndex: playerIdx,
        );
      });
      return;
    }
    if (src.proposalIndex == proposalIdx &&
        src.isTeamA == isTeamA &&
        src.playerIndex == playerIdx) {
      setState(() => _swapSource = null);
      return;
    }

    final list = List<ProposedMatch>.from(activePreview.proposals);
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

    HapticFeedback.selectionClick();
    setState(() {
      _manualPreview = MatchmakingResult(
        proposals: list,
        waitingQueue: activePreview.waitingQueue,
        warning: activePreview.warning,
      );
      _swapSource = null;
    });
  }

  void _showUndoSnackBar(String message) {
    if (!mounted) return;
    final notifier = ref.read(activeSessionProvider.notifier);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(message),
        action: notifier.canUndo
            ? SnackBarAction(
                label: 'UNDO',
                onPressed: () async {
                  await notifier.undoLastAction();
                  ref.read(localLanServerProvider.notifier).notifyClients();
                },
              )
            : null,
      ),
    );
  }

  Future<void> _deployProposal(
    ProposedMatch p,
    SessionStateData data, {
    required bool startImmediately,
  }) async {
    HapticFeedback.mediumImpact();
    await ref
        .read(activeSessionProvider.notifier)
        .assignProposal(p, startImmediately: startImmediately);
    if (mounted) {
      setState(() {
        _manualPreview = null;
        _swapSource = null;
      });
    }
    final nextPods = const MatchmakingEngine().previewUpNextPods(
      session: data.session!,
      sessionPlayers: ref.read(activeSessionProvider).value?.sessionPlayers ?? [],
      sessionMatches: ref.read(activeSessionProvider).value?.matches ?? [],
      podCount: 1,
    );
    await ref.read(announcerServiceProvider).announceCourtCall(
          courtName: p.court.name,
          teamALabel: p.teamA.map((e) => e.player.shortName).join(' & '),
          teamBLabel: p.teamB.map((e) => e.player.shortName).join(' & '),
          onDeck: nextPods.isEmpty ? const [] : nextPods.first,
        );
    ref.read(localLanServerProvider.notifier).notifyClients();
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(activeSessionProvider);
    final announcerMode = ref.watch(announcerModeProvider);
    final lanState = ref.watch(localLanServerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Session'),
        actions: [
          if (sessionAsync.value?.session != null) ...[
            IconButton(
              tooltip: announcerMode == AnnouncerMode.muted
                  ? 'Voice Callouts Muted (Tap to Enable)'
                  : 'Voice Callouts ON (Tap to Mute)',
              icon: Icon(
                announcerMode == AnnouncerMode.muted
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined,
                color: announcerMode == AnnouncerMode.voiceOn
                    ? AppColors.courtTeal
                    : null,
              ),
              onPressed: () async {
                HapticFeedback.lightImpact();
                final next =
                    ref.read(announcerModeProvider.notifier).toggle();
                await ref.read(announcerServiceProvider).announceToggle(next);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text(
                        next == AnnouncerMode.voiceOn
                            ? 'Voice callouts ON'
                            : 'Voice callouts muted',
                      ),
                    ),
                  );
                }
              },
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'fees') _openFeeTrackerSheet(context, sessionAsync.value!);
                if (v == 'end') _confirmEndSession(context, sessionAsync.value!);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'fees',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.payments_outlined),
                    title: Text('Fees & Payments'),
                  ),
                ),
                PopupMenuItem(
                  value: 'end',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.flag_outlined, color: AppColors.error),
                    title: Text('End Session & Recap'),
                  ),
                ),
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
              subtitle:
                  'Start a session to manage courts, visual paddle stacks, and instant matchups.',
              action: FilledButton.icon(
                onPressed: () => showModalBottomSheet<bool>(
                  context: context,
                  useRootNavigator: true,
                  isScrollControlled: true,
                  builder: (_) => const CreateSessionSheet(),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Start New Session'),
              ),
            );
          }

          final preview = _effectivePreview(data);
          final pods = const MatchmakingEngine().previewUpNextPods(
            session: session,
            sessionPlayers: data.sessionPlayers,
            sessionMatches: data.matches,
            modeOverride: _modeOverride,
            podCount: 3,
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = constraints.maxWidth >= 780;
              final heroAndTools = _buildSessionHeroAndActions(
                context,
                data,
                lanState.isRunning,
              );
              final courtsColumn = _buildCourtsAndStagingPane(
                context,
                data,
                preview,
                pods,
              );
              final queueColumn = _buildPaddleStackPane(context, data);

              if (isTablet) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: RefreshIndicator(
                        onRefresh: () =>
                            ref.read(activeSessionProvider.notifier).refresh(),
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            ...heroAndTools,
                            ...courtsColumn,
                          ],
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 4,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: queueColumn,
                      ),
                    ),
                  ],
                );
              }

              return RefreshIndicator(
                onRefresh: () =>
                    ref.read(activeSessionProvider.notifier).refresh(),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ...heroAndTools,
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment(value: 0, label: Text('All')),
                        ButtonSegment(
                          value: 1,
                          label: Text('Courts (${data.courts.length})'),
                        ),
                        ButtonSegment(
                          value: 2,
                          label: Text('Queue (${data.eligiblePlayers.length})'),
                        ),
                      ],
                      selected: {_mobileSection},
                      onSelectionChanged: (s) {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileSection = s.first);
                      },
                    ),
                    const SizedBox(height: 14),
                    if (_mobileSection == 0 || _mobileSection == 1)
                      ...courtsColumn,
                    if (_mobileSection == 0) const SizedBox(height: 18),
                    if (_mobileSection == 0 || _mobileSection == 2)
                      ...queueColumn,
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _buildSessionHeroAndActions(
    BuildContext context,
    SessionStateData data,
    bool isLanRunning,
  ) {
    final session = data.session!;
    final availCount = data.availableCourts.length;
    final totalCourts = data.courts.length;

    return [
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: const BoxDecoration(gradient: AppColors.heroGradient),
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
                      '${session.format.toUpperCase()} • ${session.category.label} • To ${session.targetScore} • ${data.eligiblePlayers.length} Ready • ${data.completedMatches.length} Played',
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
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              avatar: Icon(
                Icons.qr_code_2,
                size: 16,
                color: isLanRunning ? AppColors.success : null,
              ),
              label: Text(isLanRunning ? 'QR Live' : 'QR Queue'),
              onPressed: () => _openQrShareSheet(context, data),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.tv_outlined, size: 16),
              label: const Text('TV Board'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CourtBoardScreen(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.person_add_outlined, size: 16),
              label: const Text('Add Player'),
              onPressed: () => _openAddPlayerSheet(context),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.payments_outlined, size: 16),
              label: const Text('Fees'),
              onPressed: () => _openFeeTrackerSheet(context, data),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _buildCourtsAndStagingPane(
    BuildContext context,
    SessionStateData data,
    MatchmakingResult preview,
    List<List<SessionPlayer>> pods,
  ) {
    final session = data.session!;
    final matchById = {for (final m in data.matches) m.id: m};

    return [
      // Courts Section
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
            onPressed: () async {
              await ref.read(activeSessionProvider.notifier).addCourt();
              if (mounted) {
                setState(() {
                  _manualPreview = null;
                  _swapSource = null;
                });
              }
              ref.read(localLanServerProvider.notifier).notifyClients();
            },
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
        final canDeleteCourt = data.courts.length > 1;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _CourtCard(
            court: court,
            match: activeMatch,
            targetMinutes: session.targetMatchMinutes,
            onConfigureCourt: () => _openCourtConfigSheet(
              context,
              court,
              data,
            ),
            onStartMatch: activeMatch != null && activeMatch.status == 'reserved'
                ? () async {
                    await ref
                        .read(activeSessionProvider.notifier)
                        .startMatch(activeMatch.id);
                    ref.read(localLanServerProvider.notifier).notifyClients();
                  }
                : null,
            onRepeatCall: activeMatch != null
                ? () => ref.read(announcerServiceProvider).announceCourtCall(
                      courtName: court.name,
                      teamALabel: activeMatch.teamALabel,
                      teamBLabel: activeMatch.teamBLabel,
                    )
                : null,
            onRecordScore: activeMatch != null
                ? () => _openScoreSheet(context, activeMatch, court)
                : null,
            onCancelMatch: activeMatch != null
                ? () => _cancelMatch(activeMatch)
                : null,
            onTapPlayer: activeMatch != null
                ? (player) =>
                    _openSubstituteSheet(context, activeMatch, player, data)
                : null,
            onToggleUnavailable: !court.isOccupied
                ? () async {
                    await ref
                        .read(activeSessionProvider.notifier)
                        .toggleCourtAvailability(court);
                    if (mounted) {
                      setState(() {
                        _manualPreview = null;
                        _swapSource = null;
                      });
                    }
                    ref.read(localLanServerProvider.notifier).notifyClients();
                  }
                : null,
            onDeleteCourt: !court.isOccupied && canDeleteCourt
                ? () => _confirmDeleteCourt(context, court, data)
                : null,
          ),
        );
      }),
      const SizedBox(height: 14),

      // Always-Live Staged Matchmaking Controls
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              'Staged Up Next',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(
                onPressed: () => _openManualMatchSheet(context, data),
                child: const Text('Manual'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _regeneratePreview,
                icon: const Icon(Icons.shuffle, size: 18),
                label: const Text('Shuffle'),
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
            final selected = (_modeOverride ?? session.matchmakingMode) == m;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(m.label),
                selected: selected,
                onSelected: (_) {
                  setState(() {
                    _modeOverride = m;
                    _manualPreview = null;
                    _swapSource = null;
                  });
                },
              ),
            );
          }).toList(),
        ),
      ),
      if (preview.warning != null) ...[
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              preview.warning!,
              style: const TextStyle(color: AppColors.warning),
            ),
          ),
        ),
      ],
      if (preview.proposals.isNotEmpty) ...[
        const SizedBox(height: 10),
        ...preview.proposals.asMap().entries.map((entry) {
          final idx = entry.key;
          final p = entry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Staged • ${p.court.name}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                          overflow: TextOverflow.ellipsis,
                        ),
                        StatusBadge(
                          label: p.qualityLabel,
                          color: AppColors.courtTeal,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ...p.teamA.asMap().entries.map((e) {
                          final isSel = _swapSource?.proposalIndex == idx &&
                              _swapSource?.isTeamA == true &&
                              _swapSource?.playerIndex == e.key;
                          return ActionChip(
                            label: Text(
                                '${e.value.player.shortName} (${e.value.player.gender.dbValue})'),
                            backgroundColor: isSel
                                ? AppColors.accentGold.withValues(alpha: 0.35)
                                : null,
                            onPressed: () => _handlePreviewPlayerTap(
                              preview,
                              idx,
                              true,
                              e.key,
                            ),
                          );
                        }),
                        Text(
                          'vs',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        ...p.teamB.asMap().entries.map((e) {
                          final isSel = _swapSource?.proposalIndex == idx &&
                              _swapSource?.isTeamA == false &&
                              _swapSource?.playerIndex == e.key;
                          return ActionChip(
                            label: Text(
                                '${e.value.player.shortName} (${e.value.player.gender.dbValue})'),
                            backgroundColor: isSel
                                ? AppColors.accentGold.withValues(alpha: 0.35)
                                : null,
                            onPressed: () => _handlePreviewPlayerTap(
                              preview,
                              idx,
                              false,
                              e.key,
                            ),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _deployProposal(
                              p,
                              data,
                              startImmediately: true,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: Text('Start on ${p.court.name}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Call Court (Hold)',
                          onPressed: () => _deployProposal(
                            p,
                            data,
                            startImmediately: false,
                          ),
                          icon: const Icon(Icons.campaign_outlined, size: 20),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        if (preview.proposals.length > 1)
          FilledButton.icon(
            onPressed: () async {
              await ref
                  .read(activeSessionProvider.notifier)
                  .assignAllProposals(preview.proposals);
              if (mounted) {
                setState(() {
                  _manualPreview = null;
                  _swapSource = null;
                });
              }
              ref.read(localLanServerProvider.notifier).notifyClients();
            },
            icon: const Icon(Icons.playlist_add_check),
            label: Text('Start All ${preview.proposals.length} Staged Matches'),
          ),
      ] else if (pods.isNotEmpty) ...[
        const SizedBox(height: 10),
        ...pods.asMap().entries.map((e) {
          final label = switch (e.key) {
            0 => 'On Deck',
            1 => 'In the Hole',
            _ => 'Up Third',
          };
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Card(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    StatusBadge(
                      label: label,
                      color: e.key == 0
                          ? AppColors.courtTeal
                          : AppColors.textMutedLight,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        e.value.map((p) => p.player.shortName).join(' • '),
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
        }),
      ],
    ];
  }

  List<Widget> _buildPaddleStackPane(
    BuildContext context,
    SessionStateData data,
  ) {
    final session = data.session!;
    final waiting = data.eligiblePlayers;
    final others = data.sessionPlayers
        .where((sp) => !sp.status.isEligibleForMatch)
        .toList();

    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              'Paddle Stack (${waiting.length} Waiting)',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          if (_duoLinkFirstPlayerId != null)
            TextButton(
              onPressed: () => setState(() => _duoLinkFirstPlayerId = null),
              child: const Text('Cancel Duo'),
            ),
        ],
      ),
      if (_duoLinkFirstPlayerId != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Tap another player’s 🔗 button to lock them as a Duo.',
            style: TextStyle(
              color: AppColors.courtTeal,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      const SizedBox(height: 6),
      ...waiting.asMap().entries.map((entry) {
        final idx = entry.key;
        final sp = entry.value;
        final waitMins = DateTime.now()
            .toUtc()
            .difference(sp.waitingSince.toUtc())
            .inMinutes
            .clamp(0, 999);
        final isDuoSelected = _duoLinkFirstPlayerId == sp.playerId;

        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Card(
            child: ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: idx < 4
                    ? AppColors.courtTeal.withValues(alpha: 0.16)
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Text(
                  '${idx + 1}',
                  style: AppTextStyles.tabular.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: idx < 4 ? AppColors.courtTeal : null,
                  ),
                ),
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      sp.player.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (sp.partnerGroupId != null) ...[
                    const SizedBox(width: 6),
                    const StatusBadge(label: 'DUO', color: AppColors.courtPurple),
                  ],
                ],
              ),
              subtitle: Text(
                '${sp.gamesPlayed} GP • ${waitMins}m wait • ${sp.player.gender.label}${sp.player.skillRating != null ? ' • ${sp.player.skillRating!.toStringAsFixed(1)}' : ''}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (idx > 0)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Move Up in Queue',
                      icon: const Icon(Icons.arrow_upward, size: 17),
                      onPressed: () async {
                        await ref
                            .read(activeSessionProvider.notifier)
                            .swapQueueOrder(
                              sp.playerId,
                              waiting[idx - 1].playerId,
                            );
                        ref
                            .read(localLanServerProvider.notifier)
                            .notifyClients();
                      },
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: sp.partnerGroupId != null
                        ? 'Unlink Duo'
                        : 'Link Duo Partner',
                    icon: Icon(
                      sp.partnerGroupId != null ? Icons.link_off : Icons.link,
                      size: 18,
                      color: isDuoSelected
                          ? AppColors.accentGold
                          : (sp.partnerGroupId != null
                              ? AppColors.courtPurple
                              : null),
                    ),
                    onPressed: () async {
                      if (sp.partnerGroupId != null) {
                        await ref
                            .read(activeSessionProvider.notifier)
                            .unlinkDuo(sp.playerId);
                        return;
                      }
                      if (_duoLinkFirstPlayerId == null) {
                        setState(() => _duoLinkFirstPlayerId = sp.playerId);
                      } else if (_duoLinkFirstPlayerId == sp.playerId) {
                        setState(() => _duoLinkFirstPlayerId = null);
                      } else {
                        final firstId = _duoLinkFirstPlayerId!;
                        setState(() => _duoLinkFirstPlayerId = null);
                        await ref
                            .read(activeSessionProvider.notifier)
                            .linkDuo(firstId, sp.playerId);
                      }
                    },
                  ),
                  PopupMenuButton<SessionAttendanceStatus>(
                    onSelected: (next) async {
                      await ref
                          .read(activeSessionProvider.notifier)
                          .setPlayerStatus(sp.playerId, next);
                      ref.read(localLanServerProvider.notifier).notifyClients();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: SessionAttendanceStatus.resting,
                        child: Text('Resting'),
                      ),
                      PopupMenuItem(
                        value: SessionAttendanceStatus.leftSession,
                        child: Text('Left Session'),
                      ),
                    ],
                    child: const Icon(Icons.more_vert, size: 18),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
      if (others.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          'Playing / Resting / Left (${others.length})',
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        ...others.map((sp) {
          final color = switch (sp.status) {
            SessionAttendanceStatus.playing => AppColors.primaryNavy,
            SessionAttendanceStatus.resting => AppColors.warning,
            SessionAttendanceStatus.leftSession => AppColors.error,
            _ => AppColors.success,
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
                  'Games: ${sp.gamesPlayed} • ${sp.player.gender.label}${session.feeMode != SessionFeeMode.none ? ' • ${sp.paymentStatus.label}' : ''}',
                ),
                trailing: sp.status == SessionAttendanceStatus.playing
                    ? StatusBadge(label: sp.status.label, color: color)
                    : PopupMenuButton<SessionAttendanceStatus>(
                        onSelected: (next) async {
                          await ref
                              .read(activeSessionProvider.notifier)
                              .setPlayerStatus(sp.playerId, next);
                          ref
                              .read(localLanServerProvider.notifier)
                              .notifyClients();
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: SessionAttendanceStatus.available,
                            child: Text('Back in Queue'),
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
    ];
  }

  Future<void> _openScoreSheet(
    BuildContext context,
    MatchRecord match,
    Court court,
  ) async {
    final completed = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => ScoreEntrySheet(
        match: match,
        nextCourtLabel: court.name,
        onCompletedAndDeployNext: () async {
          final freshData = ref.read(activeSessionProvider).value;
          if (freshData?.session == null) return;
          final nextRes = const MatchmakingEngine().generate(
            session: freshData!.session!,
            courts: freshData.courts.where((c) => c.id == court.id).toList(),
            sessionPlayers: freshData.sessionPlayers,
            sessionMatches: freshData.matches,
            modeOverride: _modeOverride,
          );
          if (nextRes.proposals.isNotEmpty) {
            await _deployProposal(
              nextRes.proposals.first,
              freshData,
              startImmediately: true,
            );
          }
        },
      ),
    );
    if (completed == true) {
      ref.read(localLanServerProvider.notifier).notifyClients();
      _showUndoSnackBar('Score recorded on ${court.name}.');
    }
  }

  Future<void> _cancelMatch(MatchRecord match) async {
    try {
      await ref
          .read(activeSessionProvider.notifier)
          .cancelMatch(match.id, reason: 'Cancelled by organizer');
      ref.read(localLanServerProvider.notifier).notifyClients();
      _showUndoSnackBar('Match cancelled.');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openSubstituteSheet(
    BuildContext context,
    MatchRecord match,
    Player outPlayer,
    SessionStateData data,
  ) async {
    final candidates = data.eligiblePlayers;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.all(16),
        shrinkWrap: true,
        children: [
          Text(
            'Sub Missing / Resting Player',
            style: Theme.of(ctx)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Replacing ${outPlayer.shortName} (wait credit preserved on Resting):',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No waiting players available to substitute.'),
            )
          else
            ...candidates.map(
              (sp) => ListTile(
                dense: true,
                title: Text(sp.player.displayName),
                subtitle: Text('${sp.gamesPlayed} GP • ${sp.player.gender.label}'),
                trailing: const FilledButton(
                  onPressed: null,
                  child: Text('Sub In'),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await ref
                      .read(activeSessionProvider.notifier)
                      .substitutePlayer(
                        matchId: match.id,
                        outPlayerId: outPlayer.id,
                        inPlayerId: sp.playerId,
                      );
                  ref.read(localLanServerProvider.notifier).notifyClients();
                  _showUndoSnackBar(
                    'Subbed ${sp.player.shortName} in for ${outPlayer.shortName}.',
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openCourtConfigSheet(
    BuildContext context,
    Court court,
    SessionStateData data,
  ) async {
    final canDelete = data.courts.length > 1;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _CourtConfigSheet(
        court: court,
        canDelete: canDelete,
        onSave: (name, tier, modeOverride, clearMode) async {
          await ref.read(activeSessionProvider.notifier).updateCourtConfig(
                court,
                name: name,
                tier: tier,
                modeOverride: modeOverride,
                clearModeOverride: clearMode,
              );
          ref.read(localLanServerProvider.notifier).notifyClients();
        },
        onDelete: () => _confirmDeleteCourt(context, court, data),
      ),
    );
  }

  Future<bool> _confirmDeleteCourt(
    BuildContext context,
    Court court,
    SessionStateData data,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final session = data.session;
    final remaining = data.courts.length - 1;
    final rentNote = session?.feeMode == SessionFeeMode.courtRent
        ? '\n\nCourt rent split will automatically recalculate for $remaining court${remaining == 1 ? '' : 's'}.'
        : '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Delete ${court.name}?'),
        content: Text(
          'Removes ${court.name} from this live session. Past completed matches will stay in history.$rentNote',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;

    try {
      await ref.read(activeSessionProvider.notifier).removeCourt(court);
      if (mounted) {
        setState(() {
          _manualPreview = null;
          _swapSource = null;
        });
      }
      ref.read(localLanServerProvider.notifier).notifyClients();
      _showUndoSnackBar('${court.name} deleted');
      return true;
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
      return false;
    }
  }

  Future<void> _openQrShareSheet(
    BuildContext context,
    SessionStateData data,
  ) async {
    final session = data.session!;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final lan = ref.watch(localLanServerProvider);
          final isLocalhostOnly =
              lan.url != null && lan.url!.contains('127.0.0.1');
          final qrTarget = lan.joinUrl ?? 'SHEESHABALL:${session.joinCode ?? ''}';

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Live Queue QR & Local Wi-Fi Server',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Connect all phones to the SAME Wi-Fi or turn on this phone’s Hotspot, then scan the QR code to join the queue & view courts live.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.borderLight),
                      ),
                      child: QrImageView(
                        data: qrTarget,
                        version: QrVersions.auto,
                        size: 200,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (lan.isRunning && lan.joinUrl != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        StatusBadge(
                          label: lan.selfCheckPassed
                              ? 'SERVER LIVE • PORT ${lan.port ?? 8080}'
                              : 'SERVER STARTING',
                          color: lan.selfCheckPassed
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (isLocalhostOnly)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'No Wi-Fi / Hotspot IP detected (only 127.0.0.1). Connect to Wi-Fi or turn ON Mobile Hotspot, then tap Restart — or enter your phone IP below.',
                          style: TextStyle(
                            color: AppColors.warning,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    SelectableText(
                      'Player Check-In: ${lan.joinUrl}\nTV Board: ${lan.boardUrl}',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.tabular.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tip: If public venue Wi-Fi blocks connections, turn ON this phone’s Mobile Hotspot and have players connect to it.',
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    if (lan.candidateUrls.length > 1) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: lan.candidateUrls.map((u) {
                          return ChoiceChip(
                            label: Text(u.replaceFirst('http://', '')),
                            selected: lan.url == u,
                            onSelected: (_) => ref
                                .read(localLanServerProvider.notifier)
                                .selectUrl(u),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: lan.joinUrl!),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Check-in link copied.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy, size: 17),
                            label: const Text('Copy Link'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                ref.read(localLanServerProvider.notifier).stop(),
                            icon: const Icon(Icons.stop_circle_outlined,
                                size: 18),
                            label: const Text('Stop Server'),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    if (lan.error != null) ...[
                      Text(
                        lan.error!,
                        style: const TextStyle(color: AppColors.error),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed: () =>
                          ref.read(localLanServerProvider.notifier).start(
                                onMutated: () {
                                  ref
                                      .read(activeSessionProvider.notifier)
                                      .refresh();
                                  ref.invalidate(playersProvider);
                                },
                              ),
                      icon: const Icon(Icons.wifi_tethering),
                      label: const Text('Start Local Wi-Fi Live Server'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openFeeTrackerSheet(
    BuildContext context,
    SessionStateData data,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _FeeTrackerSheet(),
    );
  }

  Future<void> _openAddPlayerSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _AddPlayerModalContent(
        onCreateNew: (name, gender, stars) async {
          final skillLevel = stars < 2.5
              ? SkillLevel.beginner
              : (stars < 3.5
                  ? SkillLevel.intermediate
                  : (stars < 4.5 ? SkillLevel.advanced : SkillLevel.open));
          final created = await ref.read(playersProvider.notifier).addPlayer(
                fullName: name,
                gender: gender,
                skillLevel: skillLevel,
                skillRating: stars,
              );
          await ref.read(activeSessionProvider.notifier).addPlayer(created.id);
          ref.read(localLanServerProvider.notifier).notifyClients();
        },
        onAddExistingBatch: (playerIds) async {
          for (final id in playerIds) {
            await ref.read(activeSessionProvider.notifier).addPlayer(id);
          }
          ref.read(localLanServerProvider.notifier).notifyClients();
        },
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
      useRootNavigator: true,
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
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Court'),
                    items: data.availableCourts
                        .map((c) =>
                            DropdownMenuItem(value: c, child: Text(c.name)))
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
                      ref.read(localLanServerProvider.notifier).notifyClients();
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

  Future<void> _confirmEndSession(
    BuildContext context,
    SessionStateData snapshotBeforeEnd,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final endedId =
          await ref.read(activeSessionProvider.notifier).endSession();
      ref.read(localLanServerProvider.notifier).notifyClients();
      if (endedId != null && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SessionRecapScreen(data: snapshotBeforeEnd),
          ),
        );
      }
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
    this.targetMinutes = 15,
    this.onConfigureCourt,
    this.onStartMatch,
    this.onRepeatCall,
    this.onRecordScore,
    this.onCancelMatch,
    this.onTapPlayer,
    this.onToggleUnavailable,
    this.onDeleteCourt,
  });

  final Court court;
  final MatchRecord? match;
  final int targetMinutes;
  final VoidCallback? onConfigureCourt;
  final VoidCallback? onStartMatch;
  final VoidCallback? onRepeatCall;
  final VoidCallback? onRecordScore;
  final VoidCallback? onCancelMatch;
  final void Function(Player)? onTapPlayer;
  final VoidCallback? onToggleUnavailable;
  final VoidCallback? onDeleteCourt;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (court.status) {
      CourtStatus.available => AppColors.success,
      CourtStatus.reserved => AppColors.warning,
      CourtStatus.inProgress => AppColors.primaryNavy,
      CourtStatus.unavailable => AppColors.error,
    };

    final elapsedMins = match?.startedAt != null
        ? DateTime.now().toUtc().difference(match!.startedAt!.toUtc()).inMinutes
        : 0;
    final isOverdue =
        court.status == CourtStatus.inProgress && elapsedMins >= targetMinutes;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 5,
              color: isOverdue ? AppColors.warning : statusColor,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Text(
                                court.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              StatusBadge(
                                label: court.status == CourtStatus.reserved
                                    ? 'Called'
                                    : court.status.label,
                                color: statusColor,
                              ),
                              if (court.tier != CourtTier.open)
                                StatusBadge(
                                  label: court.tier.label,
                                  color: AppColors.courtPurple,
                                ),
                            ],
                          ),
                        ),
                        if (match?.startedAt != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: LiveElapsedBadge(
                              startedAt: match!.startedAt!,
                              targetMinutes: targetMinutes,
                            ),
                          ),
                        if (onRepeatCall != null)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 32, height: 32),
                            tooltip: 'Announce Court',
                            icon: const Icon(Icons.campaign_outlined, size: 19),
                            onPressed: onRepeatCall,
                          ),
                        if (onConfigureCourt != null)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 32, height: 32),
                            tooltip: 'Court Settings',
                            icon: const Icon(Icons.tune, size: 18),
                            onPressed: onConfigureCourt,
                          ),
                        if (onToggleUnavailable != null)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 32, height: 32),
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
                        if (onDeleteCourt != null)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 32, height: 32),
                            tooltip: 'Delete Court',
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 19,
                              color: AppColors.error,
                            ),
                            onPressed: onDeleteCourt,
                          ),
                      ],
                    ),
                    if (match != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.surfaceElevatedDark
                              : AppColors.surfaceSubtleLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context)
                                .dividerColor
                                .withValues(alpha: 0.6),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Team A (Teal) vs Team B (Gold) court halves
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color:
                                    AppColors.courtTeal.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border(
                                  left: BorderSide(
                                    color: AppColors.courtTeal,
                                    width: 3,
                                  ),
                                ),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'A',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.courtTeal,
                                    ),
                                  ),
                                  ...match!.teamAPlayers.map((p) => ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        label: Text(p.shortName),
                                        onPressed: onTapPlayer == null
                                            ? null
                                            : () => onTapPlayer!(p),
                                      )),
                                ],
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(child: Divider(height: 1)),
                                  Padding(
                                    padding:
                                        EdgeInsets.symmetric(horizontal: 8),
                                    child: Text(
                                      'VS',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textMutedLight,
                                      ),
                                    ),
                                  ),
                                  Expanded(child: Divider(height: 1)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppColors.accentGold
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                                border: Border(
                                  left: BorderSide(
                                    color: AppColors.accentGold,
                                    width: 3,
                                  ),
                                ),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'B',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                  ...match!.teamBPlayers.map((p) => ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        label: Text(p.shortName),
                                        onPressed: onTapPlayer == null
                                            ? null
                                            : () => onTapPlayer!(p),
                                      )),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                if (onStartMatch != null)
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () {
                                        HapticFeedback.mediumImpact();
                                        onStartMatch!();
                                      },
                                      icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 18),
                                      label: const Text('Start Match'),
                                    ),
                                  )
                                else if (onRecordScore != null)
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () {
                                        HapticFeedback.lightImpact();
                                        onRecordScore!();
                                      },
                                      icon: const Icon(
                                          Icons.scoreboard_outlined,
                                          size: 18),
                                      label: const Text('Record Score'),
                                    ),
                                  ),
                                if (onCancelMatch != null) ...[
                                  const SizedBox(width: 6),
                                  IconButton.outlined(
                                    tooltip: 'Cancel Match',
                                    icon: const Icon(Icons.close,
                                        color: AppColors.error, size: 18),
                                    onPressed: onCancelMatch,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ] else if (court.status == CourtStatus.unavailable) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Court unavailable',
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

class _CourtConfigSheet extends StatefulWidget {
  const _CourtConfigSheet({
    required this.court,
    required this.canDelete,
    required this.onSave,
    required this.onDelete,
  });

  final Court court;
  final bool canDelete;
  final Future<void> Function(
    String name,
    CourtTier tier,
    MatchmakingMode? modeOverride,
    bool clearMode,
  ) onSave;
  final Future<bool> Function() onDelete;

  @override
  State<_CourtConfigSheet> createState() => _CourtConfigSheetState();
}

class _CourtConfigSheetState extends State<_CourtConfigSheet> {
  late final TextEditingController _nameCtrl;
  late CourtTier _tier;
  MatchmakingMode? _modeOverride;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.court.name);
    _tier = widget.court.tier;
    _modeOverride = widget.court.modeOverride;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Configure ${widget.court.name}',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Court Label'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<CourtTier>(
              initialValue: _tier,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Court Skill Tier'),
              items: CourtTier.values
                  .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _tier = v);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MatchmakingMode?>(
              initialValue: _modeOverride,
              isExpanded: true,
              decoration:
                  const InputDecoration(labelText: 'Rotation Override'),
              items: [
                const DropdownMenuItem<MatchmakingMode?>(
                  value: null,
                  child: Text('Use Session Default'),
                ),
                ...MatchmakingMode.values
                    .where((m) => m != MatchmakingMode.manual)
                    .map(
                      (m) => DropdownMenuItem<MatchmakingMode?>(
                        value: m,
                        child: Text(m.label),
                      ),
                    ),
              ],
              onChanged: (v) => setState(() => _modeOverride = v),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      try {
                        await widget.onSave(
                          _nameCtrl.text,
                          _tier,
                          _modeOverride,
                          _modeOverride == null,
                        );
                        if (context.mounted) Navigator.of(context).pop();
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: Text(_saving ? 'Saving...' : 'Save Court Settings'),
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: BorderSide(
                  color: (!widget.court.isOccupied && widget.canDelete)
                      ? AppColors.error.withValues(alpha: 0.6)
                      : Theme.of(context).dividerColor,
                ),
              ),
              onPressed: (_saving || widget.court.isOccupied || !widget.canDelete)
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      try {
                        final deleted = await widget.onDelete();
                        if (deleted && context.mounted) {
                          Navigator.of(context).pop();
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete Court'),
            ),
            if (widget.court.isOccupied)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Finish or cancel the active match on this court before deleting it.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else if (!widget.canDelete)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Keep at least 1 court in an active session.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FeeTrackerSheet extends ConsumerStatefulWidget {
  const _FeeTrackerSheet();

  @override
  ConsumerState<_FeeTrackerSheet> createState() => _FeeTrackerSheetState();
}

class _FeeTrackerSheetState extends ConsumerState<_FeeTrackerSheet> {
  final _amountCtrl = TextEditingController();
  final _rentRateCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController();
  final _extrasCtrl = TextEditingController();
  SessionFeeMode _mode = SessionFeeMode.courtRent;
  double _peakSurcharge = 0;
  double? _peakHoursOverride;
  bool _initialized = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _rentRateCtrl.dispose();
    _hoursCtrl.dispose();
    _extrasCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(activeSessionProvider).value;
    final session = data?.session;
    if (data == null || session == null) return const SizedBox.shrink();

    if (!_initialized) {
      _initialized = true;
      _mode = session.feeMode;
      _amountCtrl.text =
          session.feeAmount > 0 ? session.feeAmount.toStringAsFixed(0) : '250';
      _rentRateCtrl.text = session.courtRentRate > 0
          ? session.courtRentRate.toStringAsFixed(0)
          : '400';
      _hoursCtrl.text = session.sessionHours.toStringAsFixed(
        session.sessionHours.truncateToDouble() == session.sessionHours ? 0 : 1,
      );
      _extrasCtrl.text =
          session.extraFees > 0 ? session.extraFees.toStringAsFixed(0) : '0';
      _peakSurcharge = session.peakSurchargePerHour;
      _peakHoursOverride = session.peakHoursOverride;
    }

    final players = data.sessionPlayers;
    final billableCount = players
        .where((p) => p.paymentStatus != PaymentStatus.waived)
        .length;
    final breakdown = session.computeFeeBreakdown(
      courtCount: data.courts.length,
      billablePlayers: billableCount,
    );
    final perPlayerFee = breakdown.perPlayer;
    final paidCount =
        players.where((p) => p.paymentStatus.isSettled).length;
    final collected = players
        .where((p) =>
            p.paymentStatus == PaymentStatus.paidCash ||
            p.paymentStatus == PaymentStatus.paidEwallet)
        .fold<double>(
          0,
          (sum, p) => sum + (p.amountPaid > 0 ? p.amountPaid : perPlayerFee),
        );
    final expected = billableCount * perPlayerFee;
    final sym = session.currencySymbol;

    return DraggableScrollableSheet(
      initialChildSize: 0.84,
      maxChildSize: 0.94,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scrollCtrl) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: ListView(
            controller: scrollCtrl,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Fees & Court Rent',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      final msg = ExportService.buildUnpaidSummaryText(
                        sessionName: session.name,
                        currencySymbol: sym,
                        perPlayerFee: perPlayerFee,
                        players: players,
                      );
                      Clipboard.setData(ClipboardData(text: msg));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Payment summary copied to clipboard.'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy Summary'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<SessionFeeMode>(
                      initialValue: _mode,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Fee Mode'),
                      items: SessionFeeMode.values
                          .map((m) =>
                              DropdownMenuItem(value: m, child: Text(m.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _mode = v);
                      },
                    ),
                  ),
                  if (_mode == SessionFeeMode.fixed ||
                      _mode == SessionFeeMode.splitTotal) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _amountCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: _mode == SessionFeeMode.splitTotal
                              ? 'Total ($sym)'
                              : 'Per Player ($sym)',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      final val = double.tryParse(_amountCtrl.text.trim()) ?? 0;
                      final rate =
                          double.tryParse(_rentRateCtrl.text.trim()) ?? 0;
                      final hrs =
                          double.tryParse(_hoursCtrl.text.trim()) ?? 2.0;
                      final extras =
                          double.tryParse(_extrasCtrl.text.trim()) ?? 0;
                      await ref
                          .read(activeSessionProvider.notifier)
                          .updateSessionFees(
                            feeMode: _mode,
                            feeAmount: val,
                            courtRentRate: rate,
                            sessionHours: hrs,
                            extraFees: extras,
                            peakSurchargePerHour: _peakSurcharge,
                            peakStartHour: 18,
                            peakHoursOverride: _peakHoursOverride,
                            updatePeakHoursOverride: true,
                          );
                    },
                    child: const Text('Apply'),
                  ),
                ],
              ),
              if (_mode == SessionFeeMode.courtRent) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rentRateCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Rent/Court/Hr ($sym)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _hoursCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'Hours'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _extrasCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(labelText: 'Balls/Extra'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '6 PM+ Lights:',
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    for (final add in [0.0, 50.0, 100.0, 150.0])
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          add == 0 ? 'Off' : '+$sym${add.toStringAsFixed(0)}/hr',
                        ),
                        selected: (_peakSurcharge - add).abs() < 0.01,
                        onSelected: (_) =>
                            setState(() => _peakSurcharge = add),
                      ),
                  ],
                ),
                if (_peakSurcharge > 0) ...[
                  const SizedBox(height: 6),
                  Builder(
                    builder: (context) {
                      final hrs =
                          double.tryParse(_hoursCtrl.text.trim()) ?? session.sessionHours;
                      final autoPeak = PlayingSession.computePeakHours(
                        startLocal: session.startedAt.toLocal(),
                        sessionHours: hrs,
                        peakStartHour: 18,
                      );
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              'Auto (${autoPeak.toStringAsFixed(autoPeak.truncateToDouble() == autoPeak ? 0 : 1)}h)',
                            ),
                            selected: _peakHoursOverride == null,
                            onSelected: (_) =>
                                setState(() => _peakHoursOverride = null),
                          ),
                          for (final ph in [1.0, 2.0, hrs])
                            if (ph > 0 && ph <= hrs)
                              ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  ph == hrs
                                      ? 'All (${hrs.toStringAsFixed(hrs.truncateToDouble() == hrs ? 0 : 1)}h)'
                                      : '${ph.toStringAsFixed(0)}h peak',
                                ),
                                selected: _peakHoursOverride != null &&
                                    (_peakHoursOverride! - ph).abs() < 0.01,
                                onSelected: (_) =>
                                    setState(() => _peakHoursOverride = ph),
                              ),
                        ],
                      );
                    },
                  ),
                ],
              ],
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (session.feeMode == SessionFeeMode.courtRent) ...[
                        Text(
                          '${data.courts.length} ct × $sym${session.courtRentRate.toStringAsFixed(0)}/hr × ${session.sessionHours.toStringAsFixed(session.sessionHours.truncateToDouble() == session.sessionHours ? 0 : 1)}h${breakdown.peakSurchargeTotal > 0 ? ' + ${breakdown.peakHours.toStringAsFixed(breakdown.peakHours.truncateToDouble() == breakdown.peakHours ? 0 : 1)}h 6PM+ ($sym${breakdown.peakSurchargeTotal.toStringAsFixed(0)})' : ''}${session.extraFees > 0 ? ' + $sym${session.extraFees.toStringAsFixed(0)} extras' : ''} = $sym${breakdown.totalCost.toStringAsFixed(0)} total',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        '$paidCount/${players.length} Settled • $sym${collected.toStringAsFixed(0)} / $sym${expected.toStringAsFixed(0)} collected ($sym${perPlayerFee.toStringAsFixed(0)}/player)',
                        style: AppTextStyles.tabular
                            .copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ...players.map((sp) {
                final color = switch (sp.paymentStatus) {
                  PaymentStatus.paidCash => AppColors.success,
                  PaymentStatus.paidEwallet => AppColors.courtBlue,
                  PaymentStatus.waived => AppColors.courtPurple,
                  PaymentStatus.unpaid => AppColors.warning,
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
                      trailing: PopupMenuButton<PaymentStatus>(
                        onSelected: (next) => ref
                            .read(activeSessionProvider.notifier)
                            .updatePaymentStatus(
                              sp.playerId,
                              next,
                              amountPaid: next == PaymentStatus.unpaid ||
                                      next == PaymentStatus.waived
                                  ? 0
                                  : perPlayerFee,
                            ),
                        itemBuilder: (_) => PaymentStatus.values
                            .map((s) => PopupMenuItem(
                                  value: s,
                                  child: Text(s.label),
                                ))
                            .toList(),
                        child: StatusBadge(
                          label: '${sp.paymentStatus.label} ▾',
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
    );
  }
}

class _AddPlayerModalContent extends ConsumerStatefulWidget {
  const _AddPlayerModalContent({
    required this.onCreateNew,
    required this.onAddExistingBatch,
  });

  final Future<void> Function(String name, PlayerGender gender, double stars)
      onCreateNew;
  final Future<void> Function(List<String> playerIds) onAddExistingBatch;

  @override
  ConsumerState<_AddPlayerModalContent> createState() =>
      _AddPlayerModalContentState();
}

class _AddPlayerModalContentState extends ConsumerState<_AddPlayerModalContent> {
  final _nameCtrl = TextEditingController();
  int _tab = 0; // 0 = From Roster, 1 = New Player
  String _search = '';
  final Set<String> _selectedIds = {};
  PlayerGender _gender = PlayerGender.male;
  double _stars = 3.0;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allPlayers =
        (ref.watch(playersProvider).value ?? []).where((p) => !p.isArchived);
    final existingIds =
        (ref.watch(activeSessionProvider).value?.sessionPlayers ?? [])
            .where((sp) => sp.status != SessionAttendanceStatus.leftSession)
            .map((sp) => sp.playerId)
            .toSet();
    final candidates = allPlayers
        .where((p) => !existingIds.contains(p.id))
        .where((p) =>
            _search.isEmpty ||
            p.displayName.toLowerCase().contains(_search))
        .toList();

    final effectiveTab = (candidates.isEmpty && _search.isEmpty) ? 1 : _tab;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add Player to Queue',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('From Roster')),
                ButtonSegment(value: 1, label: Text('New Player')),
              ],
              selected: {effectiveTab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
            const SizedBox(height: 14),
            if (effectiveTab == 0) ...[
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search roster...',
                  prefixIcon: Icon(Icons.search, size: 20),
                  isDense: true,
                ),
                onChanged: (v) =>
                    setState(() => _search = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 10),
              if (candidates.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No matching players found. Switch to New Player to add someone.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: candidates.map((p) {
                    final sel = _selectedIds.contains(p.id);
                    final s = StarRatingHelper.starsForPlayer(
                      elo: p.doublesRating,
                      explicitSkillRating: p.skillRating,
                      rankedMatchesPlayed: p.doublesRankedMatches,
                    );
                    return FilterChip(
                      label: Text(
                        '${p.shortName} • ★${s.toStringAsFixed(1)}',
                      ),
                      selected: sel,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedIds.add(p.id);
                          } else {
                            _selectedIds.remove(p.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: (_saving || _selectedIds.isEmpty)
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          await widget
                              .onAddExistingBatch(_selectedIds.toList());
                          if (context.mounted) Navigator.of(context).pop();
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                child: Text(
                  _saving
                      ? 'Adding...'
                      : 'Add Selected (${_selectedIds.length})',
                ),
              ),
            ] else ...[
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Player Name',
                  hintText: 'e.g. Alex Cruz',
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<PlayerGender>(
                segments: const [
                  ButtonSegment(
                      value: PlayerGender.male, label: Text('Male')),
                  ButtonSegment(
                      value: PlayerGender.female, label: Text('Female')),
                ],
                selected: {_gender},
                onSelectionChanged: (s) => setState(() => _gender = s.first),
              ),
              const SizedBox(height: 14),
              StarRatingPicker(
                value: _stars,
                onChanged: (s) => setState(() => _stars = s),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving
                    ? null
                    : () async {
                        final n = _nameCtrl.text.trim();
                        if (n.isEmpty) return;
                        setState(() => _saving = true);
                        try {
                          await widget.onCreateNew(n, _gender, _stars);
                          if (context.mounted) Navigator.of(context).pop();
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                child: Text(_saving ? 'Adding...' : 'Add & Join Queue'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
