import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AppConstants {
  const AppConstants._();

  static const String appName = 'Sheeshaball';
  static const String appTagline = 'Matchmaking Queue & Brackets';

  // Elo defaults (authoritative values live in app_settings table)
  static const int defaultStartingRating = 1200;
  static const int defaultPlacementMatches = 5;
  static const int defaultProvisionalK = 64;
  static const int defaultStandardK = 32;

  static DateTime toLocalTime(DateTime utc) {
    return utc.toLocal();
  }

  static String formatManilaDateTime(DateTime utc) => formatLocalDateTime(utc);

  static String formatManilaTime(DateTime utc) => formatLocalTime(utc);

  static String formatManilaDate(DateTime utc) => formatLocalDate(utc);

  static String formatLocalDateTime(DateTime utc) {
    final local = toLocalTime(utc);
    return DateFormat('MMM d, yyyy • h:mm a').format(local);
  }

  static String formatLocalTime(DateTime utc) {
    final local = toLocalTime(utc);
    return DateFormat('h:mm a').format(local);
  }

  static String formatLocalDate(DateTime utc) {
    final local = toLocalTime(utc);
    return DateFormat('MMM d, yyyy').format(local);
  }
}

class RankTierInfo {
  const RankTierInfo({
    required this.name,
    required this.color,
    this.minRating,
    this.maxRating,
    this.isPlacement = false,
  });

  final String name;
  final Color color;
  final int? minRating;
  final int? maxRating;
  final bool isPlacement;

  static const List<RankTierInfo> defaults = [
    RankTierInfo(name: 'Unranked', color: Color(0xFF6B7280), isPlacement: true),
    RankTierInfo(name: 'Bronze', color: Color(0xFFB45309), minRating: 0, maxRating: 1099),
    RankTierInfo(name: 'Silver', color: Color(0xFF64748B), minRating: 1100, maxRating: 1299),
    RankTierInfo(name: 'Gold', color: Color(0xFFD97706), minRating: 1300, maxRating: 1499),
    RankTierInfo(name: 'Platinum', color: Color(0xFF0284C7), minRating: 1500, maxRating: 1699),
    RankTierInfo(name: 'Diamond', color: Color(0xFF4F46E5), minRating: 1700, maxRating: 1899),
    RankTierInfo(name: 'Master', color: Color(0xFF9333EA), minRating: 1900, maxRating: 2099),
    RankTierInfo(name: 'Grandmaster', color: Color(0xFFDC2626), minRating: 2100),
  ];

  static RankTierInfo forPlayer({
    required int rating,
    required int rankedMatchesPlayed,
    int placementMatches = AppConstants.defaultPlacementMatches,
  }) {
    if (rankedMatchesPlayed < placementMatches) {
      return defaults.first;
    }
    for (final tier in defaults.skip(1)) {
      final minOk = tier.minRating == null || rating >= tier.minRating!;
      final maxOk = tier.maxRating == null || rating <= tier.maxRating!;
      if (minOk && maxOk) return tier;
    }
    return defaults.last;
  }
}

/// Converts internal matchmaking rating (default 1200) into friendly
/// 2.0★–5.0★ pickleball half-star skill ratings for all user-facing UI.
class StarRatingHelper {
  const StarRatingHelper._();

  static const List<double> selectableStars = [
    2.0,
    2.5,
    3.0,
    3.5,
    4.0,
    4.5,
    5.0,
  ];

  static double snapHalfStar(double raw) {
    final clamped = raw.clamp(1.0, 5.0);
    return (clamped * 2).round() / 2.0;
  }

  static double starsFromElo(int elo) {
    if (elo < 1000) return 2.0;
    if (elo < 1100) return 2.5;
    if (elo < 1250) return 3.0;
    if (elo < 1350) return 3.5;
    if (elo < 1450) return 4.0;
    if (elo < 1600) return 4.5;
    return 5.0;
  }

  static double starsForPlayer({
    required int elo,
    double? explicitSkillRating,
    required int rankedMatchesPlayed,
  }) {
    if (explicitSkillRating != null && rankedMatchesPlayed == 0) {
      return snapHalfStar(explicitSkillRating);
    }
    return starsFromElo(elo);
  }

  static int eloFromStars(double stars) {
    final snapped = snapHalfStar(stars);
    return (1200 + ((snapped - 3.0) * 200).round()).clamp(800, 1800);
  }

  static String labelForStars(double stars) {
    if (stars < 2.5) return 'Beginner';
    if (stars < 3.0) return 'Novice';
    if (stars < 3.5) return 'Intermediate';
    if (stars < 4.0) return 'Solid';
    if (stars < 4.5) return 'Advanced';
    if (stars < 5.0) return 'Competitive';
    return 'Pro';
  }

  static Color colorForStars(double stars) {
    if (stars < 2.5) return const Color(0xFF64748B);
    if (stars < 3.0) return const Color(0xFFB45309);
    if (stars < 3.5) return const Color(0xFF1D4ED8);
    if (stars < 4.0) return const Color(0xFF0D9488);
    if (stars < 4.5) return const Color(0xFFD97706);
    if (stars < 5.0) return const Color(0xFF7E22CE);
    return const Color(0xFFE5BE50);
  }

  static String formatStars(double stars) {
    final snapped = snapHalfStar(stars);
    return snapped.toStringAsFixed(1);
  }

  static String balanceLabel(double ratingDiff) {
    if (ratingDiff <= 40) return 'Even Match';
    if (ratingDiff <= 100) return 'Close Match';
    return 'Mixed Skill';
  }
}
