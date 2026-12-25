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

enum CourtTier {
  open('open', 'Open / All'),
  beginner('beginner', 'Social / <3.0'),
  intermediate('intermediate', 'Interm. 3.0–3.75'),
  competitive('competitive', 'Comp. 3.75+'),
  king('king', 'King Court');

  const CourtTier(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CourtTier fromDb(String? v) {
    return CourtTier.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => CourtTier.open,
    );
  }
}

enum PaymentStatus {
  unpaid('unpaid', 'Unpaid'),
  paidCash('paid_cash', 'Cash'),
  paidEwallet('paid_ewallet', 'E-Wallet'),
  waived('waived', 'Host / Free');

  const PaymentStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isSettled => this != PaymentStatus.unpaid;

  static PaymentStatus fromDb(String? v) {
    return PaymentStatus.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => PaymentStatus.unpaid,
    );
  }
}

enum SessionFeeMode {
  none('none', 'No Fee'),
  fixed('fixed', 'Fixed / Player'),
  splitTotal('split_total', 'Split Total Cost'),
  courtRent('court_rent', 'Court Rent Split');

  const SessionFeeMode(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SessionFeeMode fromDb(String? v) {
    return SessionFeeMode.values.firstWhere(
      (e) => e.dbValue == v,
      orElse: () => SessionFeeMode.none,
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
    this.maxConsecutiveWins = 2,
    this.targetMatchMinutes = 15,
    this.autoStage = true,
    this.joinCode,
    this.allowSelfCheckin = true,
    this.feeMode = SessionFeeMode.none,
    this.feeAmount = 0,
    this.courtRentRate = 0,
    this.sessionHours = 2.0,
    this.extraFees = 0,
    this.peakSurchargePerHour = 0,
    this.peakStartHour = 18,
    this.peakHoursOverride,
    this.currencySymbol = '₱',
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
  final int? maxConsecutiveWins;
  final int targetMatchMinutes;
  final bool autoStage;
  final String? joinCode;
  final bool allowSelfCheckin;
  final SessionFeeMode feeMode;
  final double feeAmount;
  final double courtRentRate;
  final double sessionHours;
  final double extraFees;
  final double peakSurchargePerHour;
  final int peakStartHour;
  final double? peakHoursOverride;
  final String currencySymbol;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Computes how many hours of a session fall at or after [peakStartHour]:00
  /// (default 18 = 6:00 PM local time).
  static double computePeakHours({
    required DateTime startLocal,
    required double sessionHours,
    int peakStartHour = 18,
  }) {
    if (sessionHours <= 0) return 0.0;
    final startDec = startLocal.hour + (startLocal.minute / 60.0);
    final endDec = startDec + sessionHours;
    final overlapStart = startDec > peakStartHour ? startDec : peakStartHour.toDouble();
    final overlap = endDec - overlapStart;
    if (overlap <= 0) return 0.0;
    return overlap.clamp(0.0, sessionHours);
  }

  /// Computes total session cost & rounded per-player share dynamically,
  /// including optional 6 PM+ peak/lights court surcharge.
  ({
    double totalCost,
    double perPlayer,
    double peakHours,
    double peakSurchargeTotal,
  }) computeFeeBreakdown({
    required int courtCount,
    required int billablePlayers,
  }) {
    final safePlayers = billablePlayers < 1 ? 1 : billablePlayers;
    final safeCourts = courtCount < 1 ? 1 : courtCount;
    return switch (feeMode) {
      SessionFeeMode.none => (
          totalCost: 0.0,
          perPlayer: 0.0,
          peakHours: 0.0,
          peakSurchargeTotal: 0.0,
        ),
      SessionFeeMode.fixed => (
          totalCost: feeAmount * safePlayers,
          perPlayer: feeAmount,
          peakHours: 0.0,
          peakSurchargeTotal: 0.0,
        ),
      SessionFeeMode.splitTotal => (
          totalCost: feeAmount,
          perPlayer: (feeAmount / safePlayers).ceilToDouble(),
          peakHours: 0.0,
          peakSurchargeTotal: 0.0,
        ),
      SessionFeeMode.courtRent => () {
          final autoPeak = computePeakHours(
            startLocal: startedAt.toLocal(),
            sessionHours: sessionHours,
            peakStartHour: peakStartHour,
          );
          final effectivePeak =
              (peakHoursOverride ?? autoPeak).clamp(0.0, sessionHours);
          final peakTotal = peakSurchargePerHour * safeCourts * effectivePeak;
          final baseTotal = courtRentRate * safeCourts * sessionHours;
          final total = baseTotal + peakTotal + extraFees;
          return (
            totalCost: total,
            perPlayer: (total / safePlayers).ceilToDouble(),
            peakHours: effectivePeak,
            peakSurchargeTotal: peakTotal,
          );
        }(),
    };
  }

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
      maxConsecutiveWins: json.containsKey('max_consecutive_wins')
          ? (json['max_consecutive_wins'] as num?)?.toInt()
          : 2,
      targetMatchMinutes: (json['target_match_minutes'] as num?)?.toInt() ?? 15,
      autoStage: (json['auto_stage'] as bool?) ?? true,
      joinCode: json['join_code'] as String?,
      allowSelfCheckin: (json['allow_self_checkin'] as bool?) ?? true,
      feeMode: SessionFeeMode.fromDb(json['fee_mode'] as String?),
      feeAmount: (json['fee_amount'] as num?)?.toDouble() ?? 0,
      courtRentRate: (json['court_rent_rate'] as num?)?.toDouble() ?? 0,
      sessionHours: (json['session_hours'] as num?)?.toDouble() ?? 2.0,
      extraFees: (json['extra_fees'] as num?)?.toDouble() ?? 0,
      peakSurchargePerHour:
          (json['peak_surcharge_per_hour'] as num?)?.toDouble() ?? 0,
      peakStartHour: (json['peak_start_hour'] as num?)?.toInt() ?? 18,
      peakHoursOverride: (json['peak_hours_override'] as num?)?.toDouble(),
      currencySymbol: (json['currency_symbol'] as String?) ?? '₱',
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
    this.gamesOffset = 0,
    this.partnerGroupId,
    this.paymentStatus = PaymentStatus.unpaid,
    this.amountPaid = 0,
    this.isGuest = false,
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
  final int gamesOffset;
  final String? partnerGroupId;
  final PaymentStatus paymentStatus;
  final double amountPaid;
  final bool isGuest;

  /// Wave-fairness adjusted games count so late joiners don't hog courts.
  int get effectiveGames => gamesPlayed + gamesOffset;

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
      gamesOffset: (json['games_offset'] as num?)?.toInt() ?? 0,
      partnerGroupId: json['partner_group_id'] as String?,
      paymentStatus: PaymentStatus.fromDb(json['payment_status'] as String?),
      amountPaid: (json['amount_paid'] as num?)?.toDouble() ?? 0,
      isGuest: (json['is_guest'] as bool?) ?? false,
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
    this.tier = CourtTier.open,
    this.modeOverride,
  });

  final String id;
  final String sessionId;
  final int courtNumber;
  final String name;
  final CourtStatus status;
  final String? currentMatchId;
  final CourtTier tier;
  final MatchmakingMode? modeOverride;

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
      tier: CourtTier.fromDb(json['tier'] as String?),
      modeOverride: json['mode_override'] != null
          ? MatchmakingMode.fromDb(json['mode_override'] as String)
          : null,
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
      final g = a.effectiveGames.compareTo(b.effectiveGames);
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
