class LeaderboardEntry {
  const LeaderboardEntry({
    required this.playerId,
    required this.fullName,
    this.nickname,
    required this.rating,
    required this.highestRating,
    required this.rankedMatchesPlayed,
    required this.matchesPlayed,
    required this.wins,
    required this.losses,
    required this.winPercentage,
    required this.recentForm,
    required this.currentStreak,
  });

  final String playerId;
  final String fullName;
  final String? nickname;
  final int rating;
  final int highestRating;
  final int rankedMatchesPlayed;
  final int matchesPlayed;
  final int wins;
  final int losses;
  final double winPercentage;
  final String recentForm;
  final int currentStreak;

  String get displayName =>
      (nickname != null && nickname!.trim().isNotEmpty)
          ? '$fullName (${nickname!.trim()})'
          : fullName;

  factory LeaderboardEntry.fromJson(Map<String, dynamic> json) {
    return LeaderboardEntry(
      playerId: json['player_id'] as String,
      fullName: json['full_name'] as String,
      nickname: json['nickname'] as String?,
      rating: (json['rating'] as num).toInt(),
      highestRating: (json['highest_rating'] as num).toInt(),
      rankedMatchesPlayed: (json['ranked_matches_played'] as num).toInt(),
      matchesPlayed: (json['matches_played'] as num).toInt(),
      wins: (json['wins'] as num).toInt(),
      losses: (json['losses'] as num).toInt(),
      winPercentage: (json['win_percentage'] as num).toDouble(),
      recentForm: (json['recent_form'] as String?) ?? '',
      currentStreak: (json['current_streak'] as num?)?.toInt() ?? 0,
    );
  }
}
