import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';

class SheeshaballLogo extends StatelessWidget {
  const SheeshaballLogo({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryNavy, AppColors.courtTeal],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryNavy.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.sports_tennis_rounded,
        size: size * 0.56,
        color: AppColors.accentGold,
      ),
    );
  }
}

/// Subtle multi-color court accent bar.
class CourtAccentBar extends StatelessWidget {
  const CourtAccentBar({super.key, this.height = 3});

  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: const Row(
          children: [
            Expanded(child: ColoredBox(color: AppColors.courtBlue)),
            Expanded(child: ColoredBox(color: AppColors.courtTeal)),
            Expanded(child: ColoredBox(color: AppColors.courtGold)),
            Expanded(child: ColoredBox(color: AppColors.accentGold)),
          ],
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.name,
    this.radius = 20,
    this.highlightColor,
  });

  final String name;
  final double radius;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .take(2)
        .map((e) => e[0].toUpperCase())
        .join();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = highlightColor?.withValues(alpha: 0.14) ??
        (isDark
            ? AppColors.surfaceElevatedDark
            : AppColors.surfaceSubtleLight);
    final fg = highlightColor ??
        (isDark ? AppColors.accentGold : AppColors.primaryNavy);

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
          color: (highlightColor ?? Theme.of(context).colorScheme.outline)
              .withValues(alpha: 0.5),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: fg,
          fontSize: radius * 0.62,
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.tabular.copyWith(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TierBadge extends StatelessWidget {
  const TierBadge({
    super.key,
    required this.rating,
    required this.rankedMatchesPlayed,
  });

  final int rating;
  final int rankedMatchesPlayed;

  @override
  Widget build(BuildContext context) {
    final stars = StarRatingHelper.starsFromElo(rating);
    return StarRatingBadge(stars: stars, compact: true);
  }
}

/// Displays a player's 5-star pickleball rating with gold star icons.
class StarRatingBadge extends StatelessWidget {
  const StarRatingBadge({
    super.key,
    required this.stars,
    this.compact = false,
    this.showLabel = false,
  });

  final double stars;
  final bool compact;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final snapped = StarRatingHelper.snapHalfStar(stars);
    final accent = StarRatingHelper.colorForStars(snapped);
    final labelText = showLabel
        ? '${StarRatingHelper.formatStars(snapped)} • ${StarRatingHelper.labelForStars(snapped)}'
        : StarRatingHelper.formatStars(snapped);

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.accentGold.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: AppColors.accentGold.withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, size: 13, color: AppColors.courtGold),
            const SizedBox(width: 3),
            Text(
              labelText,
              style: AppTextStyles.tabular.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      );
    }

    final fullStars = snapped.floor();
    final hasHalf = (snapped - fullStars) >= 0.5;
    final emptyStars = 5 - fullStars - (hasHalf ? 1 : 0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.accentGold.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.accentGold.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < fullStars; i++)
            const Icon(Icons.star_rounded, size: 15, color: AppColors.courtGold),
          if (hasHalf)
            const Icon(Icons.star_half_rounded,
                size: 15, color: AppColors.courtGold),
          for (var i = 0; i < emptyStars; i++)
            const Icon(Icons.star_border_rounded,
                size: 15, color: AppColors.courtGold),
          const SizedBox(width: 5),
          Text(
            labelText,
            style: AppTextStyles.tabular.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive 2.0★–5.0★ half-star skill picker for player forms.
class StarRatingPicker extends StatelessWidget {
  const StarRatingPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final snapped = StarRatingHelper.snapHalfStar(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Skill Rating',
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            StarRatingBadge(stars: snapped, showLabel: true),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: StarRatingHelper.selectableStars.map((s) {
            final selected = (snapped - s).abs() < 0.01;
            return ChoiceChip(
              label: Text('★ ${s.toStringAsFixed(1)}'),
              selected: selected,
              onSelected: (_) => onChanged(s),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class LoadingStateView extends StatelessWidget {
  const LoadingStateView({super.key, this.message = 'Loading...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 36,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 44, color: AppColors.error),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class LiveElapsedBadge extends StatefulWidget {
  const LiveElapsedBadge({
    super.key,
    required this.startedAt,
    this.targetMinutes = 15,
  });

  final DateTime startedAt;
  final int targetMinutes;

  @override
  State<LiveElapsedBadge> createState() => _LiveElapsedBadgeState();
}

class _LiveElapsedBadgeState extends State<LiveElapsedBadge> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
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
    final elapsed =
        DateTime.now().toUtc().difference(widget.startedAt.toUtc());
    final totalSecs = elapsed.inSeconds < 0 ? 0 : elapsed.inSeconds;
    final mins = totalSecs ~/ 60;
    final secs = totalSecs % 60;
    final isOverdue = mins >= widget.targetMinutes;
    final color = isOverdue ? AppColors.warning : AppColors.courtTeal;
    final formatted =
        '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOverdue ? Icons.timer_off_outlined : Icons.timer_outlined,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            formatted,
            style: AppTextStyles.tabular.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
