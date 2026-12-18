import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

/// High-contrast, distraction-free full-screen Court Board designed for
/// tablets, laptops, or courtside TV displays.
class CourtBoardScreen extends ConsumerWidget {
  const CourtBoardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(activeSessionProvider).value;
    final session = data?.session;
    if (data == null || session == null) {
      return Scaffold(
        backgroundColor: AppColors.backgroundDark,
        appBar: AppBar(
          backgroundColor: AppColors.backgroundDark,
          foregroundColor: Colors.white,
          title: const Text('Court Board'),
        ),
        body: const Center(
          child: Text(
            'No active session.',
            style: TextStyle(color: Colors.white70, fontSize: 18),
          ),
        ),
      );
    }

    final matchById = {for (final m in data.matches) m.id: m};
    final upNext = const MatchmakingEngine().previewUpNext(
      session: session,
      sessionPlayers: data.sessionPlayers,
      sessionMatches: data.matches,
    );
    final waiting = data.sessionPlayers
        .where((sp) => sp.status.isEligibleForMatch)
        .toList()
      ..sort((a, b) => a.waitingSince.compareTo(b.waitingSince));

    return Scaffold(
      backgroundColor: AppColors.backgroundDark,
      appBar: AppBar(
        backgroundColor: AppColors.primaryNavy,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            const SheeshaballLogo(size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${session.name} • Live Court Board',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          const CourtAccentBar(height: 4),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'COURTS',
                  style: TextStyle(
                    color: AppColors.accentGold,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: data.courts.map((court) {
                    final match = court.currentMatchId != null
                        ? matchById[court.currentMatchId]
                        : null;
                    final isLive = court.status == CourtStatus.inProgress;
                    return Container(
                      width: 320,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceDark,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isLive
                              ? AppColors.courtTeal
                              : AppColors.borderDark,
                          width: isLive ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                court.name.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 18,
                                ),
                              ),
                              if (isLive)
                                _ElapsedBadge(
                                  startTime: match?.startedAt,
                                  color: AppColors.courtTeal,
                                )
                              else
                                StatusBadge(
                                  label: court.status.label.toUpperCase(),
                                  color: AppColors.textMutedDark,
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (match != null) ...[
                            Text(
                              match.teamALabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Text(
                                'VS',
                                style: TextStyle(
                                  color: AppColors.accentGold,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Text(
                              match.teamBLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ] else
                            const Text(
                              'OPEN COURT',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 28),
                if (upNext.isNotEmpty) ...[
                  const Text(
                    'ON DECK (UP NEXT)',
                    style: TextStyle(
                      color: AppColors.courtTeal,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevatedDark,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.courtTeal),
                    ),
                    child: Text(
                      upNext.map((p) => p.player.shortName).join('  •  '),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                Text(
                  'WAITING QUEUE (${waiting.length})',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: waiting.asMap().entries.map((e) {
                    final sp = e.value;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceDark,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.borderDark),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${e.key + 1}. ${sp.player.shortName} ',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          _ElapsedText(
                            startTime: sp.waitingSince,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 24),
                Text(
                  '${AppConstants.appName} • ${session.matchmakingMode.label}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolated timer widget that updates only the badge text every 15 seconds.
class _ElapsedBadge extends StatefulWidget {
  const _ElapsedBadge({required this.startTime, required this.color});

  final DateTime? startTime;
  final Color color;

  @override
  State<_ElapsedBadge> createState() => _ElapsedBadgeState();
}

class _ElapsedBadgeState extends State<_ElapsedBadge> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBadge(
      label: 'LIVE • ${_formatElapsed(widget.startTime)}',
      color: widget.color,
    );
  }
}

/// Isolated timer widget that updates only the inline wait-duration text.
class _ElapsedText extends StatefulWidget {
  const _ElapsedText({required this.startTime, required this.style});

  final DateTime? startTime;
  final TextStyle style;

  @override
  State<_ElapsedText> createState() => _ElapsedTextState();
}

class _ElapsedTextState extends State<_ElapsedText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text('(${_formatElapsed(widget.startTime)})', style: widget.style);
  }
}

String _formatElapsed(DateTime? start) {
  if (start == null) return '0m';
  final mins = DateTime.now().toUtc().difference(start.toUtc()).inMinutes;
  return mins < 1 ? '<1m' : '${mins}m';
}
