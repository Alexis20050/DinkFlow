class TournamentSummary {
  const TournamentSummary({
    required this.id,
    required this.name,
    required this.format,
    required this.matchFormat,
    required this.seedingMode,
    required this.status,
    required this.hasThirdPlace,
    required this.isRanked,
    required this.targetScore,
    required this.winByTwo,
    this.scoreCap,
    required this.bestOf,
    this.championTeamId,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String format; // single_elimination | round_robin | king_of_court
  final String matchFormat; // singles | doubles
  final String seedingMode;
  final String status;
  final bool hasThirdPlace;
  final bool isRanked;
  final int targetScore;
  final bool winByTwo;
  final int? scoreCap;
  final int bestOf;
  final String? championTeamId;
  final DateTime createdAt;

  factory TournamentSummary.fromJson(Map<String, dynamic> json) {
    return TournamentSummary(
      id: json['id'] as String,
      name: json['name'] as String,
      format: json['format'] as String,
      matchFormat: (json['match_format'] as String?) ?? 'doubles',
      seedingMode: (json['seeding_mode'] as String?) ?? 'rating',
      status: json['status'] as String,
      hasThirdPlace: (json['has_third_place'] as bool?) ?? false,
      isRanked: (json['is_ranked'] as bool?) ?? false,
      targetScore: (json['target_score'] as num?)?.toInt() ?? 11,
      winByTwo: (json['win_by_two'] as bool?) ?? true,
      scoreCap: (json['score_cap'] as num?)?.toInt(),
      bestOf: (json['best_of'] as num?)?.toInt() ?? 1,
      championTeamId: json['champion_team_id'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class TournamentTeam {
  const TournamentTeam({
    required this.id,
    required this.name,
    required this.playerIds,
    this.seed,
  });

  final String id;
  final String name;
  final List<String> playerIds;
  final int? seed;
}

class BracketEntryNode {
  const BracketEntryNode({
    required this.id,
    required this.tournamentId,
    required this.roundNumber,
    required this.matchIndex,
    required this.isThirdPlace,
    this.bracketSide = 'winners',
    this.isBracketReset = false,
    this.matchId,
    this.teamAId,
    this.teamBId,
    this.winnerTeamId,
    required this.isBye,
    this.nextBracketEntryId,
    this.nextSlot,
    this.loserNextBracketEntryId,
    this.loserNextSlot,
    this.teamAScore,
    this.teamBScore,
    this.matchStatus,
  });

  final String id;
  final String tournamentId;
  final int roundNumber;
  final int matchIndex;
  final bool isThirdPlace;
  final String bracketSide; // winners | losers | finals
  final bool isBracketReset;
  final String? matchId;
  final String? teamAId;
  final String? teamBId;
  final String? winnerTeamId;
  final bool isBye;
  final String? nextBracketEntryId;
  final String? nextSlot;
  final String? loserNextBracketEntryId;
  final String? loserNextSlot;
  final int? teamAScore;
  final int? teamBScore;
  final String? matchStatus;

  factory BracketEntryNode.fromJson(Map<String, dynamic> json) {
    final m = json['matches'] as Map<String, dynamic>?;
    return BracketEntryNode(
      id: json['id'] as String,
      tournamentId: json['tournament_id'] as String,
      roundNumber: (json['round_number'] as num).toInt(),
      matchIndex: (json['match_index'] as num).toInt(),
      isThirdPlace: (json['is_third_place'] as bool?) ?? false,
      bracketSide: (json['bracket_side'] as String?) ?? 'winners',
      isBracketReset: (json['is_bracket_reset'] as bool?) ?? false,
      matchId: json['match_id'] as String?,
      teamAId: json['team_a_id'] as String?,
      teamBId: json['team_b_id'] as String?,
      winnerTeamId: json['winner_team_id'] as String?,
      isBye: (json['is_bye'] as bool?) ?? false,
      nextBracketEntryId: json['next_bracket_entry_id'] as String?,
      nextSlot: json['next_slot'] as String?,
      loserNextBracketEntryId: json['loser_next_bracket_entry_id'] as String?,
      loserNextSlot: json['loser_next_slot'] as String?,
      teamAScore: (m?['team_a_score'] as num?)?.toInt(),
      teamBScore: (m?['team_b_score'] as num?)?.toInt(),
      matchStatus: m?['status'] as String?,
    );
  }
}

class TournamentDetailData {
  const TournamentDetailData({
    required this.tournament,
    required this.teams,
    required this.bracketEntries,
  });

  final TournamentSummary tournament;
  final Map<String, TournamentTeam> teams;
  final List<BracketEntryNode> bracketEntries;
}
