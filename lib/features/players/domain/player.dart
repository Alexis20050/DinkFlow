enum PlayerGender {
  male('M', 'Male'),
  female('F', 'Female');

  const PlayerGender(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PlayerGender fromDb(String? v) {
    return v == 'F' ? PlayerGender.female : PlayerGender.male;
  }
}

enum SkillLevel {
  beginner('Beginner'),
  intermediate('Intermediate'),
  advanced('Advanced'),
  open('Open');

  const SkillLevel(this.label);
  final String label;

  static SkillLevel fromString(String value) {
    return SkillLevel.values.firstWhere(
      (e) => e.label.toLowerCase() == value.toLowerCase(),
      orElse: () => SkillLevel.intermediate,
    );
  }
}

class PlayerRatingSummary {
  const PlayerRatingSummary({
    required this.format,
    required this.rating,
    required this.highestRating,
    required this.rankedMatchesPlayed,
  });

  final String format;
  final int rating;
  final int highestRating;
  final int rankedMatchesPlayed;

  factory PlayerRatingSummary.fromJson(Map<String, dynamic> json) {
    return PlayerRatingSummary(
      format: json['format'] as String,
      rating: (json['rating'] as num).toInt(),
      highestRating: (json['highest_rating'] as num).toInt(),
      rankedMatchesPlayed: (json['ranked_matches_played'] as num).toInt(),
    );
  }
}

class Player {
  const Player({
    required this.id,
    required this.fullName,
    this.nickname,
    this.avatarUrl,
    this.gender = PlayerGender.male,
    this.initialSkillLevel = SkillLevel.intermediate,
    this.skillRating,
    this.duprId,
    required this.isArchived,
    this.archivedAt,
    required this.registeredAt,
    this.singlesRating = 1200,
    this.singlesHighestRating = 1200,
    this.singlesRankedMatches = 0,
    this.doublesRating = 1200,
    this.doublesHighestRating = 1200,
    this.doublesRankedMatches = 0,
    this.totalMatches = 0,
    this.wins = 0,
    this.losses = 0,
    this.currentStreak = 0,
  });

  final String id;
  final String fullName;
  final String? nickname;
  final String? avatarUrl;
  final PlayerGender gender;
  final SkillLevel initialSkillLevel;
  final double? skillRating;
  final String? duprId;
  final bool isArchived;
  final DateTime? archivedAt;
  final DateTime registeredAt;
  final int singlesRating;
  final int singlesHighestRating;
  final int singlesRankedMatches;
  final int doublesRating;
  final int doublesHighestRating;
  final int doublesRankedMatches;
  final int totalMatches;
  final int wins;
  final int losses;
  final int currentStreak;

  String get displayName =>
      (nickname != null && nickname!.trim().isNotEmpty)
          ? '$fullName (${nickname!.trim()})'
          : fullName;

  String get shortName =>
      (nickname != null && nickname!.trim().isNotEmpty)
          ? nickname!.trim()
          : fullName;

  double get winPercentage =>
      totalMatches == 0 ? 0.0 : (wins / totalMatches) * 100.0;

  int ratingFor(String format) =>
      format == 'singles' ? singlesRating : doublesRating;

  int rankedMatchesFor(String format) =>
      format == 'singles' ? singlesRankedMatches : doublesRankedMatches;

  factory Player.fromJson(
    Map<String, dynamic> json, {
    int totalMatches = 0,
    int wins = 0,
    int losses = 0,
    int currentStreak = 0,
  }) {
    final ratingsList = (json['player_ratings'] as List<dynamic>?) ?? [];
    int singlesR = 1200;
    int singlesHigh = 1200;
    int singlesM = 0;
    int doublesR = 1200;
    int doublesHigh = 1200;
    int doublesM = 0;

    for (final r in ratingsList) {
      final map = r as Map<String, dynamic>;
      if (map['format'] == 'singles') {
        singlesR = (map['rating'] as num).toInt();
        singlesHigh = (map['highest_rating'] as num).toInt();
        singlesM = (map['ranked_matches_played'] as num).toInt();
      } else if (map['format'] == 'doubles') {
        doublesR = (map['rating'] as num).toInt();
        doublesHigh = (map['highest_rating'] as num).toInt();
        doublesM = (map['ranked_matches_played'] as num).toInt();
      }
    }

    return Player(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      nickname: json['nickname'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      gender: PlayerGender.fromDb(json['gender'] as String?),
      initialSkillLevel: SkillLevel.fromString(
        (json['initial_skill_level'] as String?) ?? 'Intermediate',
      ),
      skillRating: (json['skill_rating'] as num?)?.toDouble(),
      duprId: json['dupr_id'] as String?,
      isArchived: (json['is_archived'] as bool?) ?? false,
      archivedAt: json['archived_at'] != null
          ? DateTime.parse(json['archived_at'] as String)
          : null,
      registeredAt: DateTime.parse(
        (json['registered_at'] as String?) ??
            (json['created_at'] as String),
      ),
      singlesRating: singlesR,
      singlesHighestRating: singlesHigh,
      singlesRankedMatches: singlesM,
      doublesRating: doublesR,
      doublesHighestRating: doublesHigh,
      doublesRankedMatches: doublesM,
      totalMatches: totalMatches,
      wins: wins,
      losses: losses,
      currentStreak: currentStreak,
    );
  }
}
