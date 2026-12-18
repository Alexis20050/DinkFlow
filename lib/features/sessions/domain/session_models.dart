import 'package:sheeshaball/features/players/domain/player.dart';

enum SessionCategory {
  open('open', 'Open'),
  mixed('mixed', 'Mixed'),
  mens('mens', "Men's"),
  womens('womens', "Women's");

  const SessionCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SessionCategory fromDb(String? v) {
    return SessionCategory.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => SessionCategory.open,
    );
  }
}

enum SessionAttendanceStatus {
  available('available', 'Available'),
  waiting('waiting', 'Waiting'),
  playing('playing', 'Playing'),
  resting('resting', 'Resting'),
  leftSession('left_session', 'Left');

  const SessionAttendanceStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SessionAttendanceStatus fromDb(String v) {
    return SessionAttendanceStatus.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => SessionAttendanceStatus.available,
    );
  }

  bool get isEligibleForMatch =>
      this == SessionAttendanceStatus.available ||
      this == SessionAttendanceStatus.waiting;
}

enum CourtStatus {
  available('available', 'Available'),
  reserved('reserved', 'Reserved'),
  inProgress('in_progress', 'In Progress'),
  unavailable('unavailable', 'Unavailable');

  const CourtStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CourtStatus fromDb(String v) {
    return CourtStatus.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => CourtStatus.available,
    );
  }
}

enum MatchmakingMode {
  rotatingDoubles('rotating_doubles', 'Rotating Doubles'),
  balanced('balanced', 'Skill Balanced'),
  paddleStack('paddle_stack', 'Paddle Stack (FIFO)'),
  winnersStay('winners_stay', 'Winners Stay & Split'),
  kingOfCourt('king_of_court', 'King of the Court'),
  random('random', 'Random'),
  manual('manual', 'Manual');

  const MatchmakingMode(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static MatchmakingMode fromDb(String v) {
    return MatchmakingMode.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => MatchmakingMode.rotatingDoubles,
    );
  }
}

class PlayingSession {
  const PlayingSession({
    required this.id,
    required this.name,
    required this.status,
    required this.format,
    this.category = SessionCategory.open,
    required this.isRanked,
    required this.matchmakingMode,
    required this.partnerMode,
    required this.targetScore,
    required this.winByTwo,
    this.scoreCap,
    required this.bestOf,
    required this.restPeriodMinutes,
    required this.startedAt,
    this.endedAt,
  });

  final String id;
  final String name;
  final String status;
  final String format;
  final SessionCategory category;
  final bool isRanked;
  final MatchmakingMode matchmakingMode;
  final String partnerMode;
  final int targetScore;
  final bool winByTwo;
  final int? scoreCap;
  final int bestOf;
  final int restPeriodMinutes;
  final DateTime startedAt;
  final DateTime? endedAt;

  factory PlayingSession.fromJson(Map<String, dynamic> json) {
    return PlayingSession(
      id: json['id'] as String,
      name: json['name'] as String,
      status: json['status'] as String,
      format: json['format'] as String,
      category: SessionCategory.fromDb(json['category'] as String?),
      isRanked: (json['is_ranked'] as bool?) ?? false,
      matchmakingMode: MatchmakingMode.fromDb(
        (json['matchmaking_mode'] as String?) ?? 'rotating_doubles',
      ),
      partnerMode: (json['partner_mode'] as String?) ?? 'rotating',
      targetScore: (json['target_score'] as num?)?.toInt() ?? 11,
      winByTwo: (json['win_by_two'] as bool?) ?? true,
      scoreCap: (json['score_cap'] as num?)?.toInt(),
      bestOf: (json['best_of'] as num?)?.toInt() ?? 1,
      restPeriodMinutes: (json['rest_period_minutes'] as num?)?.toInt() ?? 0,
      startedAt: DateTime.parse(json['started_at'] as String),
      endedAt: json['ended_at'] != null
          ? DateTime.parse(json['ended_at'] as String)
          : null,
    );
  }
}

class SessionPlayer {
  const SessionPlayer({
    required this.id,
    required this.sessionId,
    required this.playerId,
    required this.player,
    required this.status,
    required this.waitingSince,
    this.lastPlayedAt,
    required this.gamesPlayed,
    required this.consecutiveGames,
  });

  final String id;
  final String sessionId;
  final String playerId;
  final Player player;
  final SessionAttendanceStatus status;
  final DateTime waitingSince;
  final DateTime? lastPlayedAt;
  final int gamesPlayed;
  final int consecutiveGames;

  factory SessionPlayer.fromJson(Map<String, dynamic> json) {
    final pJson = json['players'] as Map<String, dynamic>;
    return SessionPlayer(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      playerId: json['player_id'] as String,
      player: Player.fromJson(pJson),
      status: SessionAttendanceStatus.fromDb(json['status'] as String),
      waitingSince: DateTime.parse(json['waiting_since'] as String),
      lastPlayedAt: json['last_played_at'] != null
          ? DateTime.parse(json['last_played_at'] as String)
          : null,
      gamesPlayed: (json['games_played'] as num?)?.toInt() ?? 0,
      consecutiveGames: (json['consecutive_games'] as num?)?.toInt() ?? 0,
    );
  }
}

class Court {
  const Court({
    required this.id,
    required this.sessionId,
    required this.courtNumber,
    required this.name,
    required this.status,
    this.currentMatchId,
  });

  final String id;
  final String sessionId;
  final int courtNumber;
  final String name;
  final CourtStatus status;
  final String? currentMatchId;

  bool get isOccupied =>
      status == CourtStatus.reserved || status == CourtStatus.inProgress;

  factory Court.fromJson(Map<String, dynamic> json) {
    return Court(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      courtNumber: (json['court_number'] as num).toInt(),
      name: json['name'] as String,
      status: CourtStatus.fromDb(json['status'] as String),
      currentMatchId: json['current_match_id'] as String?,
    );
  }
}

class MatchRecord {
  const MatchRecord({
    required this.id,
    this.sessionId,
    this.tournamentId,
    this.courtId,
    required this.format,
    required this.isRanked,
    required this.status,
    this.winnerSide,
    required this.targetScore,
    required this.winByTwo,
    this.scoreCap,
    required this.bestOf,
    required this.teamAScore,
    required this.teamBScore,
    this.startedAt,
    this.completedAt,
    required this.teamAPlayers,
    required this.teamBPlayers,
  });

  final String id;
  final String? sessionId;
  final String? tournamentId;
  final String? courtId;
  final String format;
  final bool isRanked;
  final String status;
  final String? winnerSide;
  final int targetScore;
  final bool winByTwo;
  final int? scoreCap;
  final int bestOf;
  final int teamAScore;
  final int teamBScore;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final List<Player> teamAPlayers;
  final List<Player> teamBPlayers;

  String get teamALabel => teamAPlayers.map((p) => p.shortName).join(' & ');
  String get teamBLabel => teamBPlayers.map((p) => p.shortName).join(' & ');

  factory MatchRecord.fromJson(Map<String, dynamic> json) {
    final parts = (json['match_participants'] as List<dynamic>?) ?? [];
    final sideA = <Map<String, dynamic>>[];
    final sideB = <Map<String, dynamic>>[];
    for (final p in parts) {
      final map = p as Map<String, dynamic>;
      if (map['side'] == 'A') {
        sideA.add(map);
      } else {
        sideB.add(map);
      }
    }
    sideA.sort((a, b) => (a['slot'] as num).compareTo(b['slot'] as num));
    sideB.sort((a, b) => (a['slot'] as num).compareTo(b['slot'] as num));

    return MatchRecord(
      id: json['id'] as String,
      sessionId: json['session_id'] as String?,
      tournamentId: json['tournament_id'] as String?,
      courtId: json['court_id'] as String?,
      format: json['format'] as String,
      isRanked: (json['is_ranked'] as bool?) ?? true,
      status: json['status'] as String,
      winnerSide: json['winner_side'] as String?,
      targetScore: (json['target_score'] as num?)?.toInt() ?? 11,
      winByTwo: (json['win_by_two'] as bool?) ?? true,
      scoreCap: (json['score_cap'] as num?)?.toInt(),
      bestOf: (json['best_of'] as num?)?.toInt() ?? 1,
      teamAScore: (json['team_a_score'] as num?)?.toInt() ?? 0,
      teamBScore: (json['team_b_score'] as num?)?.toInt() ?? 0,
      startedAt: json['started_at'] != null
          ? DateTime.parse(json['started_at'] as String)
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.parse(json['completed_at'] as String)
          : null,
      teamAPlayers: sideA
          .map((e) => Player.fromJson(e['players'] as Map<String, dynamic>))
          .toList(),
      teamBPlayers: sideB
          .map((e) => Player.fromJson(e['players'] as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SessionStateData {
  const SessionStateData({
    this.session,
    this.courts = const [],
    this.sessionPlayers = const [],
    this.matches = const [],
  });

  final PlayingSession? session;
  final List<Court> courts;
  final List<SessionPlayer> sessionPlayers;
  final List<MatchRecord> matches;

  List<Court> get availableCourts =>
      courts.where((c) => c.status == CourtStatus.available).toList();

  List<SessionPlayer> get eligiblePlayers => sessionPlayers
      .where((sp) => sp.status.isEligibleForMatch)
      .toList()
    ..sort((a, b) {
      final g = a.gamesPlayed.compareTo(b.gamesPlayed);
      if (g != 0) return g;
      return a.waitingSince.compareTo(b.waitingSince);
    });

  List<MatchRecord> get activeMatches => matches
      .where((m) => m.status == 'in_progress' || m.status == 'reserved')
      .toList();

  List<MatchRecord> get completedMatches => matches
      .where((m) =>
          m.status == 'completed' ||
          m.status == 'walkover' ||
          m.status == 'forfeit')
      .toList();
}
