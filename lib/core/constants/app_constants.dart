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
