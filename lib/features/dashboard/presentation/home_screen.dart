import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/create_session_sheet.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';
import 'package:sheeshaball/features/settings/presentation/settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playersAsync = ref.watch(playersProvider);
    final sessionAsync = ref.watch(activeSessionProvider);
    final clubName =
        ref.watch(clubNameProvider).value ?? AppConstants.appTagline;

    final activePlayers =
        (playersAsync.value ?? []).where((p) => !p.isArchived).toList();
    final totalPlayers = activePlayers.length;
    final topPlayers = List.of(activePlayers)
      ..sort((a, b) {
        final sa = StarRatingHelper.starsForPlayer(
          elo: a.doublesRating,
          explicitSkillRating: a.skillRating,
          rankedMatchesPlayed: a.doublesRankedMatches,
        );
        final sb = StarRatingHelper.starsForPlayer(
          elo: b.doublesRating,
          explicitSkillRating: b.skillRating,
          rankedMatchesPlayed: b.doublesRankedMatches,
        );
        final cmp = sb.compareTo(sa);
        if (cmp != 0) return cmp;
        return b.doublesRating.compareTo(a.doublesRating);
      });
    final sessionData = sessionAsync.value;
    final activeSession = sessionData?.session;

    final presentPlayers = sessionData?.sessionPlayers
            .where((sp) => sp.status != SessionAttendanceStatus.leftSession)
            .length ??
        0;
    final activeCourts = sessionData?.courts
            .where((c) => c.status == CourtStatus.inProgress)
            .length ??
        0;
    final availableCourts = sessionData?.availableCourts.length ?? 0;
    final waitingPlayers = sessionData?.eligiblePlayers.length ?? 0;
    final completedMatches = sessionData?.completedMatches.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const SheeshaballLogo(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    AppConstants.appName,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    clubName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMutedLight,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Tournaments',
            icon: const Icon(Icons.emoji_events_outlined),
            onPressed: () => context.push('/tournaments'),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(playersProvider.notifier).refresh();
          await ref.read(activeSessionProvider.notifier).refresh();
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (activeSession != null)
              _ActiveSessionHeroCard(
                session: activeSession,
                activeCourts: activeCourts,
                availableCourts: availableCourts,
                presentPlayers: presentPlayers,
                onResume: () => context.go('/play'),
              )
            else
              _NoSessionHeroCard(
                totalPlayers: totalPlayers,
                onStart: () => _openCreateSession(context),
              ),
            const SizedBox(height: 18),
            if (activeSession != null) ...[
              const SectionHeader(title: 'Live Overview'),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.72,
                children: [
                  _MetricCard(
                    label: 'Registered Players',
                    value: '$totalPlayers',
                    icon: Icons.people_outline,
                    accent: AppColors.courtBlue,
                    onTap: () => context.go('/players'),
                  ),
                  _MetricCard(
                    label: 'Present Today',
                    value: '$presentPlayers',
                    icon: Icons.how_to_reg_outlined,
                    accent: AppColors.success,
                    onTap: () => context.go('/play'),
                  ),
                  _MetricCard(
                    label: 'Courts (Live / Free)',
                    value: '$activeCourts / $availableCourts',
                    icon: Icons.grid_view_outlined,
                    accent: AppColors.courtGold,
                    onTap: () => context.go('/play'),
                  ),
                  _MetricCard(
                    label: 'Waiting / Played',
                    value: '$waitingPlayers / $completedMatches',
                    icon: Icons.hourglass_bottom_outlined,
                    accent: AppColors.courtPurple,
                    onTap: () => context.go('/play'),
                  ),
                ],
              ),
            ] else ...[
              const SectionHeader(title: 'Club Snapshot'),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Club Roster',
                      value: '$totalPlayers',
                      icon: Icons.people_outline,
                      accent: AppColors.courtBlue,
                      onTap: () => context.go('/players'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'Standings',
                      value: 'Top ${topPlayers.length.clamp(0, 3)}',
                      icon: Icons.leaderboard_outlined,
                      accent: AppColors.courtTeal,
                      onTap: () => context.go('/rankings'),
                    ),
                  ),
                ],
              ),
              if (topPlayers.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  title: 'Top Rated Players',
                  trailing: TextButton(
                    onPressed: () => context.go('/rankings'),
                    child: const Text('Standings'),
                  ),
                ),
                const SizedBox(height: 6),
                Card(
                  child: Column(
                    children: topPlayers.take(3).toList().asMap().entries.map((entry) {
                      final i = entry.key;
                      final p = entry.value;
                      final stars = StarRatingHelper.starsForPlayer(
                        elo: p.doublesRating,
                        explicitSkillRating: p.skillRating,
                        rankedMatchesPlayed: p.doublesRankedMatches,
                      );
                      final medalColor = switch (i) {
                        0 => AppColors.accentGold,
                        1 => const Color(0xFF94A3B8),
                        _ => const Color(0xFFB45309),
                      };
                      return Column(
                        children: [
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 15,
                              backgroundColor:
                                  medalColor.withValues(alpha: 0.18),
                              child: Text(
                                '#${i + 1}',
                                style: AppTextStyles.tabular.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: medalColor,
                                ),
                              ),
                            ),
                            title: Text(
                              p.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            trailing: StarRatingBadge(
                              stars: stars,
                              compact: true,
                            ),
                            onTap: () => context.push('/players/${p.id}'),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 18),
            const SectionHeader(title: 'Quick Actions'),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.emoji_events_outlined,
                    color: AppColors.courtGold),
                title: const Text('Tournaments & Brackets',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text(
                    'Single/Double Elimination, Round Robin, Mixer & King of the Court'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/tournaments'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCreateSession(BuildContext context) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const CreateSessionSheet(),
    );
    if (created == true && context.mounted) {
      context.go('/play');
    }
  }
}

class _ActiveSessionHeroCard extends StatelessWidget {
  const _ActiveSessionHeroCard({
    required this.session,
    required this.activeCourts,
    required this.availableCourts,
    required this.presentPlayers,
    required this.onResume,
  });

  final PlayingSession session;
  final int activeCourts;
  final int availableCourts;
  final int presentPlayers;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CourtAccentBar(height: 4),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: AppColors.success.withValues(alpha: 0.6)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle,
                                size: 8, color: Color(0xFF4ADE80)),
                            SizedBox(width: 5),
                            Text(
                              'LIVE SESSION',
                              style: TextStyle(
                                color: Color(0xFF4ADE80),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Started ${AppConstants.formatManilaTime(session.startedAt)}',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    session.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${session.format.toUpperCase()} • ${session.category.label} • ${session.matchmakingMode.label} • To ${session.targetScore}',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _HeroPill(label: '$presentPlayers Players'),
                      _HeroPill(label: '$activeCourts In Play'),
                      _HeroPill(label: '$availableCourts Free'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onResume,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accentGold,
                        foregroundColor: AppColors.primaryNavy,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Resume Live Session'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: AppTextStyles.tabular.copyWith(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _NoSessionHeroCard extends StatelessWidget {
  const _NoSessionHeroCard({
    required this.totalPlayers,
    required this.onStart,
  });

  final int totalPlayers;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CourtAccentBar(height: 4),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ready for Pickleball',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$totalPlayers active players in your directory. Configure courts and start rotating matchups in seconds.',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onStart,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accentGold,
                        foregroundColor: AppColors.primaryNavy,
                      ),
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Start New Session'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 16, color: accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    value,
                    style: AppTextStyles.tabular.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 12,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
