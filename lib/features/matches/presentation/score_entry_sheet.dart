import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/services/score_draft_service.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';
import 'package:uuid/uuid.dart';

class ScoreEntrySheet extends ConsumerStatefulWidget {
  const ScoreEntrySheet({
    super.key,
    required this.match,
    this.isCorrection = false,
    this.nextCourtLabel,
    this.onCompleted,
    this.onCompletedAndDeployNext,
  });

  final MatchRecord match;
  final bool isCorrection;
  final String? nextCourtLabel;
  final Future<void> Function(
    List<GameScoreInput> games,
    String status,
    String? winnerSide,
    bool walkoverCounts,
    String idempotencyKey,
  )? onCompleted;
  final Future<void> Function()? onCompletedAndDeployNext;

  @override
  ConsumerState<ScoreEntrySheet> createState() => _ScoreEntrySheetState();
}

class _ScoreEntrySheetState extends ConsumerState<ScoreEntrySheet> {
  late List<({int scoreA, int scoreB})> _games;
  final List<List<({int scoreA, int scoreB})>> _undoStack = [];
  late String _idempotencyKey;
  int _activeGameIdx = 0;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _idempotencyKey = const Uuid().v4();
    _games = List.generate(
      widget.match.bestOf,
      (i) => (scoreA: 0, scoreB: 0),
    );
    _restoreDraft();
  }

  Future<void> _restoreDraft() async {
    if (widget.isCorrection) return;
    final draft = await ScoreDraftService.loadDraft(widget.match.id);
    if (draft != null && mounted && draft.games.isNotEmpty) {
      setState(() {
        _idempotencyKey = draft.idempotencyKey;
        _games = draft.games;
      });
    }
  }

  void _pushUndo() {
    _undoStack.add(List.of(_games));
    if (_undoStack.length > 30) _undoStack.removeAt(0);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _games = _undoStack.removeLast();
      _error = null;
    });
    _saveDraftIfNeeded();
  }

  void _saveDraftIfNeeded() {
    if (!widget.isCorrection) {
      ScoreDraftService.saveDraft(
        matchId: widget.match.id,
        games: _games,
        idempotencyKey: _idempotencyKey,
      );
    }
  }

  void _updateScore(int deltaA, int deltaB) {
    final cur = _games[_activeGameIdx];
    final nextA = (cur.scoreA + deltaA).clamp(0, 99);
    final nextB = (cur.scoreB + deltaB).clamp(0, 99);
    if (nextA == cur.scoreA && nextB == cur.scoreB) return;
    HapticFeedback.selectionClick();
    _pushUndo();
    setState(() {
      _games[_activeGameIdx] = (scoreA: nextA, scoreB: nextB);
      _error = null;
    });
    _saveDraftIfNeeded();
  }

  void _setExactScore({int? scoreA, int? scoreB}) {
    final cur = _games[_activeGameIdx];
    HapticFeedback.lightImpact();
    _pushUndo();
    setState(() {
      _games[_activeGameIdx] = (
        scoreA: (scoreA ?? cur.scoreA).clamp(0, 99),
        scoreB: (scoreB ?? cur.scoreB).clamp(0, 99),
      );
      _error = null;
    });
    _saveDraftIfNeeded();
  }

  Future<void> _promptNumericScore(bool isTeamA) async {
    final cur = _games[_activeGameIdx];
    final entered = await showDialog<int>(
      context: context,
      builder: (_) => _ScorePromptDialog(
        title: isTeamA ? 'Team A Score' : 'Team B Score',
        initialValue: (isTeamA ? cur.scoreA : cur.scoreB).toString(),
      ),
    );
    if (entered != null && mounted) {
      _setExactScore(
        scoreA: isTeamA ? entered : null,
        scoreB: isTeamA ? null : entered,
      );
    }
  }

  List<GameScoreInput> _buildPlayedGames() {
    final list = <GameScoreInput>[];
    for (var i = 0; i < _games.length; i++) {
      final g = _games[i];
      if (i == 0 || g.scoreA > 0 || g.scoreB > 0) {
        list.add(GameScoreInput(
          gameNumber: i + 1,
          teamAScore: g.scoreA,
          teamBScore: g.scoreB,
        ));
      }
    }
    return list;
  }

  Future<void> _submitStandard({bool deployNext = false}) async {
    final played = _buildPlayedGames();
    final validationErr = ScoreValidator.validateMatch(
      games: played,
      targetScore: widget.match.targetScore,
      winByTwo: widget.match.winByTwo,
      scoreCap: widget.match.scoreCap,
      bestOf: widget.match.bestOf,
    );
    if (validationErr != null) {
      setState(() => _error = validationErr);
      return;
    }

    await _executeSubmit(
      games: played,
      status: 'completed',
      winnerSide: null,
      walkoverCounts: false,
      deployNext: deployNext,
    );
  }

  Future<void> _submitQuickWinner(
    String winnerSide, {
    bool deployNext = false,
  }) async {
    final target = widget.match.targetScore;
    final games = List.generate(
      widget.match.bestOf == 3 ? 2 : 1,
      (i) => GameScoreInput(
        gameNumber: i + 1,
        teamAScore: winnerSide == 'A' ? target : 0,
        teamBScore: winnerSide == 'B' ? target : 0,
      ),
    );
    await _executeSubmit(
      games: games,
      status: 'completed',
      winnerSide: winnerSide,
      walkoverCounts: false,
      deployNext: deployNext,
    );
  }

  Future<void> _submitSpecial(String status, String winnerSide) async {
    await _executeSubmit(
      games: const [],
      status: status,
      winnerSide: winnerSide,
      walkoverCounts: false,
    );
  }

  Future<void> _executeSubmit({
    required List<GameScoreInput> games,
    required String status,
    required String? winnerSide,
    required bool walkoverCounts,
    bool deployNext = false,
  }) async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      if (widget.onCompleted != null) {
        await widget.onCompleted!(
          games,
          status,
          winnerSide,
          walkoverCounts,
          _idempotencyKey,
        );
      } else {
        await ref.read(activeSessionProvider.notifier).completeMatch(
              matchId: widget.match.id,
              games: games,
              status: status,
              winnerSide: winnerSide,
              walkoverCountsForStats: walkoverCounts,
              idempotencyKey: _idempotencyKey,
            );
      }
      if (deployNext && widget.onCompletedAndDeployNext != null) {
        await widget.onCompletedAndDeployNext!();
      }
      await ScoreDraftService.clearDraft(widget.match.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = _games[_activeGameIdx];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.isCorrection
                          ? 'Correct Match Result'
                          : 'Record Score',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'To ${widget.match.targetScore}${widget.match.winByTwo ? ' • Win by 2' : ''}${widget.match.scoreCap != null ? ' • Cap ${widget.match.scoreCap}' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Undo',
                  onPressed: _undoStack.isEmpty ? null : _undo,
                  icon: const Icon(Icons.undo),
                ),
              ],
            ),
            if (widget.match.bestOf == 3) ...[
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Game 1')),
                  ButtonSegment(value: 1, label: Text('Game 2')),
                  ButtonSegment(value: 2, label: Text('Game 3')),
                ],
                selected: {_activeGameIdx},
                onSelectionChanged: (s) =>
                    setState(() => _activeGameIdx = s.first),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _TeamScoreColumn(
                    label: 'Team A',
                    playersLabel: widget.match.teamALabel,
                    score: cur.scoreA,
                    onIncrement: () => _updateScore(1, 0),
                    onDecrement: () => _updateScore(-1, 0),
                    onQuickTarget: () =>
                        _setExactScore(scoreA: widget.match.targetScore),
                    onTapScore: () => _promptNumericScore(true),
                    targetScore: widget.match.targetScore,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'VS',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
                Expanded(
                  child: _TeamScoreColumn(
                    label: 'Team B',
                    playersLabel: widget.match.teamBLabel,
                    score: cur.scoreB,
                    onIncrement: () => _updateScore(0, 1),
                    onDecrement: () => _updateScore(0, -1),
                    onQuickTarget: () =>
                        _setExactScore(scoreB: widget.match.targetScore),
                    onTapScore: () => _promptNumericScore(false),
                    targetScore: widget.match.targetScore,
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.error, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (widget.onCompletedAndDeployNext != null && !widget.isCorrection) ...[
              FilledButton.icon(
                onPressed: _submitting
                    ? null
                    : () => _submitStandard(deployNext: true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.bolt),
                label: Text(
                  _submitting
                      ? 'Saving...'
                      : 'Save & Send Next Pod${widget.nextCourtLabel != null ? ' to ${widget.nextCourtLabel}' : ''}',
                ),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              onPressed: _submitting ? null : () => _submitStandard(),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(_submitting ? 'Saving...' : 'Save Final Score'),
            ),
            if (!widget.isCorrection) ...[
              const SizedBox(height: 10),
              Text(
                'Quick Result (1-Tap Casual)',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _submitting
                          ? null
                          : () => _submitQuickWinner(
                                'A',
                                deployNext:
                                    widget.onCompletedAndDeployNext != null,
                              ),
                      icon: const Icon(Icons.emoji_events_outlined, size: 16),
                      label: const Text('Team A Won'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _submitting
                          ? null
                          : () => _submitQuickWinner(
                                'B',
                                deployNext:
                                    widget.onCompletedAndDeployNext != null,
                              ),
                      icon: const Icon(Icons.emoji_events_outlined, size: 16),
                      label: const Text('Team B Won'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _submitting
                          ? null
                          : () => _submitSpecial('walkover', 'A'),
                      child: const Text('Walkover A'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      onPressed: _submitting
                          ? null
                          : () => _submitSpecial('walkover', 'B'),
                      child: const Text('Walkover B'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TeamScoreColumn extends StatelessWidget {
  const _TeamScoreColumn({
    required this.label,
    required this.playersLabel,
    required this.score,
    required this.onIncrement,
    required this.onDecrement,
    required this.onQuickTarget,
    required this.onTapScore,
    required this.targetScore,
  });

  final String label;
  final String playersLabel;
  final int score;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onQuickTarget;
  final VoidCallback onTapScore;
  final int targetScore;

  @override
  Widget build(BuildContext context) {
    final reachedTarget = score >= targetScore;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.surfaceElevatedDark
            : AppColors.surfaceSubtleLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: reachedTarget
              ? AppColors.success
              : Theme.of(context).colorScheme.outline,
          width: reachedTarget ? 1.8 : 1,
        ),
      ),
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
          ),
          const SizedBox(height: 3),
          Text(
            playersLabel,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: onTapScore,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              child: Text(
                '$score',
                style: AppTextStyles.tabular.copyWith(
                  fontSize: 46,
                  fontWeight: FontWeight.w900,
                  color: reachedTarget ? AppColors.success : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: OutlinedButton(
                  onPressed: onDecrement,
                  style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Icon(Icons.remove, size: 24),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 52,
                height: 52,
                child: FilledButton(
                  onPressed: onIncrement,
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Icon(Icons.add, size: 24),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: onQuickTarget,
            child: Text('Set $targetScore'),
          ),
        ],
      ),
    );
  }
}

class _ScorePromptDialog extends StatefulWidget {
  const _ScorePromptDialog({
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<_ScorePromptDialog> createState() => _ScorePromptDialogState();
}

class _ScorePromptDialogState extends State<_ScorePromptDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Score'),
        onSubmitted: (v) => Navigator.of(context).pop(int.tryParse(v.trim())),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(int.tryParse(_ctrl.text.trim())),
          child: const Text('Set'),
        ),
      ],
    );
  }
}
