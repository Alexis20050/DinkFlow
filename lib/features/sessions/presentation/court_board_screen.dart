import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/algorithms/matchmaking_engine.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/announcer_service.dart';
import 'package:sheeshaball/core/services/local_lan_server.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

/// High-contrast, distraction-free full-screen Court Board designed for
/// tablets, laptops, courtside TV displays, and PIN-locked Kiosk Mode.
class CourtBoardScreen extends ConsumerStatefulWidget {
  const CourtBoardScreen({super.key});

  @override
  ConsumerState<CourtBoardScreen> createState() => _CourtBoardScreenState();
}

class _CourtBoardScreenState extends ConsumerState<CourtBoardScreen> {
  bool _kioskLocked = false;
  String _kioskPin = '1234';

  Future<void> _toggleKiosk() async {
    if (!_kioskLocked) {
      final pin = await _promptPin('Lock Kiosk Mode', 'Set 4-digit unlock PIN');
      if (pin != null && pin.isNotEmpty && mounted) {
        setState(() {
          _kioskPin = pin;
          _kioskLocked = true;
        });
      }
    } else {
      final pin = await _promptPin('Unlock Kiosk Mode', 'Enter unlock PIN');
      if (pin == _kioskPin && mounted) {
        setState(() => _kioskLocked = false);
      } else if (pin != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Incorrect PIN.')),
        );
      }
    }
  }

  Future<String?> _promptPin(String title, String hint) {
    return showDialog<String>(
      context: context,
      builder: (_) => _PinPromptDialog(title: title, hint: hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(activeSessionProvider).value;
    final session = data?.session;
    final lanState = ref.watch(localLanServerProvider);
    final latestCallout = ref.watch(latestCalloutProvider);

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
    final pods = const MatchmakingEngine().previewUpNextPods(
      session: session,
      sessionPlayers: data.sessionPlayers,
      sessionMatches: data.matches,
      podCount: 3,
    );
    final waiting = data.eligiblePlayers;
    final qrData = lanState.joinUrl ??
        (session.joinCode != null ? 'SHEESHABALL:${session.joinCode}' : null);

    final showSpotlight = latestCallout != null &&
        DateTime.now().toUtc().difference(latestCallout.timestamp).inSeconds <
            12;

    return PopScope(
      canPop: !_kioskLocked,
      child: Scaffold(
        backgroundColor: AppColors.backgroundDark,
        appBar: AppBar(
          backgroundColor: AppColors.primaryNavy,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: !_kioskLocked,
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
          actions: [
            if (session.joinCode != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: StatusBadge(
                    label: 'CODE: ${session.joinCode}',
                    color: AppColors.accentGold,
                  ),
                ),
              ),
            IconButton(
              tooltip: _kioskLocked ? 'Unlock Kiosk' : 'Lock Kiosk Mode',
              icon: Icon(_kioskLocked ? Icons.lock : Icons.lock_open_outlined),
              onPressed: _toggleKiosk,
            ),
          ],
        ),
        body: Column(
          children: [
            const CourtAccentBar(height: 4),
            if (showSpotlight)
              Container(
                width: double.infinity,
                color: AppColors.courtTeal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.campaign, color: Colors.white, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'NOW CALLING • ${latestCallout.message}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 900;
                  final courtCardWidth = isWide
                      ? ((constraints.maxWidth - 68) /
                              (data.courts.length >= 6 ? 3 : 2))
                          .clamp(280.0, 460.0)
                      : (constraints.maxWidth - 40).clamp(260.0, 420.0);

                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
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
                                    final isLive =
                                        court.status == CourtStatus.inProgress;
                                    final isCalled =
                                        court.status == CourtStatus.reserved;
                                    return Container(
                                      width: courtCardWidth,
                                      padding: const EdgeInsets.all(18),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceDark,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: isCalled
                                              ? AppColors.accentGold
                                              : isLive
                                                  ? AppColors.courtTeal
                                                  : AppColors.borderDark,
                                          width: (isLive || isCalled) ? 2 : 1,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  court.name.toUpperCase(),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 18,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              if (isLive)
                                                _ElapsedBadge(
                                                  startTime: match?.startedAt,
                                                  targetMinutes:
                                                      session.targetMatchMinutes,
                                                )
                                              else if (isCalled)
                                                const StatusBadge(
                                                  label: 'CALLED',
                                                  color: AppColors.accentGold,
                                                )
                                              else
                                                StatusBadge(
                                                  label: court.status.label
                                                      .toUpperCase(),
                                                  color:
                                                      AppColors.textMutedDark,
                                                ),
                                            ],
                                          ),
                                          if (court.tier != CourtTier.open) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              court.tier.label.toUpperCase(),
                                              style: const TextStyle(
                                                color: AppColors.accentGold,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 12),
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
                                              padding: EdgeInsets.symmetric(
                                                  vertical: 4),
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
                              ],
                            ),
                          ),
                          if (isWide && qrData != null) ...[
                            const SizedBox(width: 20),
                            _BoardQrCard(
                              qrData: qrData,
                              subtitle: lanState.isRunning
                                  ? 'Scan on venue Wi-Fi'
                                  : 'Join Code: ${session.joinCode ?? ''}',
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 24),
                      if (pods.isNotEmpty) ...[
                        const Text(
                          'UP NEXT PODS',
                          style: TextStyle(
                            color: AppColors.courtTeal,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...pods.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final pod = entry.value;
                          final tag = switch (idx) {
                            0 => 'ON DECK',
                            1 => 'IN THE HOLE',
                            _ => 'UP THIRD',
                          };
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: idx == 0
                                    ? AppColors.surfaceElevatedDark
                                    : AppColors.surfaceDark,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: idx == 0
                                      ? AppColors.courtTeal
                                      : AppColors.borderDark,
                                ),
                              ),
                              child: Row(
                                children: [
                                  StatusBadge(
                                    label: tag,
                                    color: idx == 0
                                        ? AppColors.courtTeal
                                        : AppColors.textMutedDark,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      pod
                                          .map((p) => p.player.shortName)
                                          .join('  •  '),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: idx == 0 ? 19 : 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                        const SizedBox(height: 20),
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
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 12),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardQrCard extends StatelessWidget {
  const _BoardQrCard({required this.qrData, required this.subtitle});

  final String qrData;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 190,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accentGold),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'SCAN TO JOIN',
            style: TextStyle(
              color: AppColors.accentGold,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: QrImageView(
              data: qrData,
              version: QrVersions.auto,
              size: 136,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _PinPromptDialog extends StatefulWidget {
  const _PinPromptDialog({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<_PinPromptDialog> createState() => _PinPromptDialogState();
}

class _PinPromptDialogState extends State<_PinPromptDialog> {
  final _ctrl = TextEditingController();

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
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 4,
        decoration: InputDecoration(labelText: widget.hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

/// Isolated timer widget that updates only the badge text every 15 seconds.
class _ElapsedBadge extends StatefulWidget {
  const _ElapsedBadge({
    required this.startTime,
    this.targetMinutes = 15,
  });

  final DateTime? startTime;
  final int targetMinutes;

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
    final mins = widget.startTime == null
        ? 0
        : DateTime.now().toUtc().difference(widget.startTime!.toUtc()).inMinutes;
    final overdue = mins >= widget.targetMinutes;
    return StatusBadge(
      label: overdue
          ? 'LONG • ${_formatElapsed(widget.startTime)}'
          : 'LIVE • ${_formatElapsed(widget.startTime)}',
      color: overdue ? AppColors.warning : AppColors.courtTeal,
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
