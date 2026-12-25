import 'dart:math';

import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

class ProposedMatch {
  const ProposedMatch({
    required this.court,
    required this.format,
    required this.teamA,
    required this.teamB,
    required this.teamAAvgRating,
    required this.teamBAvgRating,
    this.repeatPartners = 0,
    this.avgWaitMinutes = 0,
  });

  final Court court;
  final String format;
  final List<SessionPlayer> teamA;
  final List<SessionPlayer> teamB;
  final double teamAAvgRating;
  final double teamBAvgRating;
  final int repeatPartners;
  final int avgWaitMinutes;

  double get ratingDiff => (teamAAvgRating - teamBAvgRating).abs();

  String get qualityLabel {
    final parts = <String>[];
    if (repeatPartners == 0) {
      parts.add('Fresh pairs');
    } else {
      parts.add('$repeatPartners repeat');
    }
    parts.add(StarRatingHelper.balanceLabel(ratingDiff));
    if (avgWaitMinutes > 0) {
      parts.add('~${avgWaitMinutes}m wait');
    }
    return parts.join(' • ');
  }

  ProposedMatch copyWith({
    Court? court,
    List<SessionPlayer>? teamA,
    List<SessionPlayer>? teamB,
    int? repeatPartners,
    int? avgWaitMinutes,
  }) {
    final newA = teamA ?? this.teamA;
    final newB = teamB ?? this.teamB;
    return ProposedMatch(
      court: court ?? this.court,
      format: format,
      teamA: newA,
      teamB: newB,
      teamAAvgRating: _avg(newA, format),
      teamBAvgRating: _avg(newB, format),
      repeatPartners: repeatPartners ?? this.repeatPartners,
      avgWaitMinutes: avgWaitMinutes ?? this.avgWaitMinutes,
    );
  }

  static double _avg(List<SessionPlayer> list, String format) {
    if (list.isEmpty) return 1200;
    final sum = list.fold<int>(0, (s, p) => s + p.player.ratingFor(format));
    return sum / list.length;
  }
}

class MatchmakingResult {
  const MatchmakingResult({
    required this.proposals,
    required this.waitingQueue,
    this.warning,
  });

  final List<ProposedMatch> proposals;
  final List<SessionPlayer> waitingQueue;
  final String? warning;
}

class MatchmakingEngine {
  const MatchmakingEngine();

  /// Computes wave-fairness offset for a late-joining player so they enter
  /// at the session median instead of playing 4+ consecutive catch-up games.
  static int computeLateJoinerOffset(List<SessionPlayer> currentPlayers) {
    final active = currentPlayers
        .where((sp) => sp.status != SessionAttendanceStatus.leftSession)
        .map((sp) => sp.gamesPlayed)
        .toList()
      ..sort();
    if (active.isEmpty) return 0;
    final mid = active.length ~/ 2;
    return active[mid];
  }

  /// Generates unstarted match proposals for currently available courts and
  /// eligible players without mutating or locking any database state.
  MatchmakingResult generate({
    required PlayingSession session,
    required List<Court> courts,
    required List<SessionPlayer> sessionPlayers,
    required List<MatchRecord> sessionMatches,
    MatchmakingMode? modeOverride,
    int? maxConsecutiveWins,
    Set<String> avoidPairKeys = const {},
    DateTime? nowUtc,
    int? seed,
  }) {
    final now = nowUtc ?? DateTime.now().toUtc();
    final rng = seed != null ? Random(seed) : Random();
    final mode = modeOverride ?? session.matchmakingMode;
    final effectiveWinCap = maxConsecutiveWins ?? session.maxConsecutiveWins;
    final playersPerMatch = session.format == 'singles' ? 2 : 4;

    final availableCourts = courts
        .where((c) => c.status == CourtStatus.available && c.currentMatchId == null)
        .toList()
      ..sort((a, b) => a.courtNumber.compareTo(b.courtNumber));

    // Exclude anyone already in an active (reserved or in_progress) match
    final activePlayerIds = <String>{};
    for (final m in sessionMatches) {
      if (m.status == 'reserved' || m.status == 'in_progress') {
        for (final p in m.teamAPlayers) {
          activePlayerIds.add(p.id);
        }
        for (final p in m.teamBPlayers) {
          activePlayerIds.add(p.id);
        }
      }
    }

    final rawEligible = sessionPlayers.where((sp) {
      if (!sp.status.isEligibleForMatch ||
          activePlayerIds.contains(sp.playerId)) {
        return false;
      }
      return switch (session.category) {
        SessionCategory.mens => sp.player.gender == PlayerGender.male,
        SessionCategory.womens => sp.player.gender == PlayerGender.female,
        _ => true,
      };
    }).toList();

    // Respect rest cooldown unless enforcing it drops below playersPerMatch
    List<SessionPlayer> eligible = rawEligible;
    if (session.restPeriodMinutes > 0 && rawEligible.length >= playersPerMatch) {
      final rested = rawEligible.where((sp) {
        if (sp.lastPlayedAt == null) return true;
        return now.difference(sp.lastPlayedAt!.toUtc()).inMinutes >=
            session.restPeriodMinutes;
      }).toList();
      if (rested.length >= playersPerMatch) {
        eligible = rested;
      }
    }

    if (availableCourts.isEmpty) {
      return MatchmakingResult(
        proposals: const [],
        waitingQueue: _sortFairQueue(eligible),
        warning: 'No courts are currently available.',
      );
    }

    if (eligible.length < playersPerMatch) {
      return MatchmakingResult(
        proposals: const [],
        waitingQueue: _sortFairQueue(eligible),
        warning:
            'Need at least $playersPerMatch eligible players for ${session.format} (currently ${eligible.length}).',
      );
    }

    // Build partner & opponent history matrices from sessionMatches
    final partnerCounts = <String, int>{};
    final opponentCounts = <String, int>{};
    for (final m in sessionMatches) {
      if (m.status == 'cancelled') continue;
      _recordPairs(m.teamAPlayers.map((e) => e.id).toList(), partnerCounts);
      _recordPairs(m.teamBPlayers.map((e) => e.id).toList(), partnerCounts);
      for (final a in m.teamAPlayers) {
        for (final b in m.teamBPlayers) {
          final key = _pairKey(a.id, b.id);
          opponentCounts[key] = (opponentCounts[key] ?? 0) + 1;
        }
      }
    }

    // Fair participation priority: fewest games -> avoid consecutive -> longest wait
    final sortedPool = _sortFairQueue(eligible);

    // Per-court tier or per-court mode override dispatch when courts are customized
    final hasPerCourtCustom = modeOverride == null &&
        availableCourts.any(
          (c) => c.tier != CourtTier.open || c.modeOverride != null,
        );
    if (hasPerCourtCustom && session.category != SessionCategory.mixed) {
      return _generatePerCourtCustom(
        session: session,
        allCourts: courts,
        availableCourts: availableCourts,
        eligible: eligible,
        sessionMatches: sessionMatches,
        partnerCounts: partnerCounts,
        opponentCounts: opponentCounts,
        avoidPairKeys: avoidPairKeys,
        effectiveWinCap: effectiveWinCap,
        playersPerMatch: playersPerMatch,
        now: now,
        rng: rng,
      );
    }

    // Classic Pickleball Queue Rotation Modes
    if (mode == MatchmakingMode.paddleStack) {
      return _generatePaddleStack(
        availableCourts: availableCourts,
        eligible: eligible,
        format: session.format,
        playersPerMatch: playersPerMatch,
        partnerCounts: partnerCounts,
        now: now,
      );
    }

    if (mode == MatchmakingMode.winnersStay) {
      return _generateWinnersStay(
        availableCourts: availableCourts,
        eligible: eligible,
        sessionMatches: sessionMatches,
        format: session.format,
        playersPerMatch: playersPerMatch,
        maxConsecutiveWins: effectiveWinCap,
        partnerCounts: partnerCounts,
        now: now,
      );
    }

    if (mode == MatchmakingMode.kingOfCourt) {
      return _generateKingOfCourt(
        courts: courts,
        availableCourts: availableCourts,
        eligible: eligible,
        sessionMatches: sessionMatches,
        format: session.format,
        playersPerMatch: playersPerMatch,
        partnerCounts: partnerCounts,
        now: now,
      );
    }

    // Mixed Doubles: 1 Male + 1 Female per team
    if (session.format == 'doubles' &&
        session.category == SessionCategory.mixed) {
      final males = sortedPool
          .where((sp) => sp.player.gender == PlayerGender.male)
          .toList();
      final females = sortedPool
          .where((sp) => sp.player.gender == PlayerGender.female)
          .toList();
      final mixedMatches = min(
        availableCourts.length,
        min(males.length ~/ 2, females.length ~/ 2),
      );
      if (mixedMatches == 0) {
        return MatchmakingResult(
          proposals: const [],
          waitingQueue: sortedPool,
          warning:
              'Mixed doubles needs at least 2 Male and 2 Female ready players.',
        );
      }

      final mixedProposals = <ProposedMatch>[];
      final assignedIds = <String>{};
      for (var i = 0; i < mixedMatches; i++) {
        final m1 = males[i * 2];
        final m2 = males[i * 2 + 1];
        final f1 = females[i * 2];
        final f2 = females[i * 2 + 1];
        assignedIds.addAll([m1.playerId, m2.playerId, f1.playerId, f2.playerId]);

        final splitA = ([m1, f1], [m2, f2]);
        final splitB = ([m1, f2], [m2, f1]);
        final costA = (partnerCounts[_pairKey(m1.playerId, f1.playerId)] ?? 0) +
            (partnerCounts[_pairKey(m2.playerId, f2.playerId)] ?? 0);
        final costB = (partnerCounts[_pairKey(m1.playerId, f2.playerId)] ?? 0) +
            (partnerCounts[_pairKey(m2.playerId, f1.playerId)] ?? 0);
        final chosen = (mode == MatchmakingMode.random && rng.nextBool())
            ? splitA
            : (costA <= costB ? splitA : splitB);

        mixedProposals.add(_buildProposal(
          court: availableCourts[i],
          format: 'doubles',
          teamA: chosen.$1,
          teamB: chosen.$2,
        ));
      }
      final remainingQueue = sortedPool
          .where((sp) => !assignedIds.contains(sp.playerId))
          .toList();
      return MatchmakingResult(
        proposals: mixedProposals,
        waitingQueue: remainingQueue,
      );
    }

    final maxMatches = min(
      availableCourts.length,
      sortedPool.length ~/ playersPerMatch,
    );

    // Select the top N*playersPerMatch players who deserve to play next
    final selectedCount = maxMatches * playersPerMatch;
    final selected = sortedPool.sublist(0, selectedCount);
    final waiting = sortedPool.sublist(selectedCount);

    final proposals = <ProposedMatch>[];

    if (session.format == 'singles') {
      final pool = List<SessionPlayer>.from(selected);
      if (mode == MatchmakingMode.random) {
        pool.shuffle(rng);
      } else {
        pool.sort((a, b) =>
            b.player.singlesRating.compareTo(a.player.singlesRating));
      }
      for (var i = 0; i < maxMatches; i++) {
        final p1 = pool[i * 2];
        final p2 = pool[i * 2 + 1];
        proposals.add(ProposedMatch(
          court: availableCourts[i],
          format: 'singles',
          teamA: [p1],
          teamB: [p2],
          teamAAvgRating: p1.player.singlesRating.toDouble(),
          teamBAvgRating: p2.player.singlesRating.toDouble(),
        ));
      }
      return MatchmakingResult(proposals: proposals, waitingQueue: waiting);
    }

    // Doubles matchmaking: partition selected players into groups of 4
    final remaining = List<SessionPlayer>.from(selected);
    if (mode == MatchmakingMode.random) {
      remaining.shuffle(rng);
      for (var i = 0; i < maxMatches; i++) {
        final group = remaining.sublist(i * 4, i * 4 + 4);
        proposals.add(_buildProposal(
          court: availableCourts[i],
          format: 'doubles',
          teamA: [group[0], group[1]],
          teamB: [group[2], group[3]],
        ));
      }
    } else {
      // Balanced or Rotating Doubles:
      // Group into quads and evaluate all 3 possible 2v2 splits per quad:
      // Split 1: (0,1) vs (2,3)
      // Split 2: (0,2) vs (1,3)
      // Split 3: (0,3) vs (1,2)
      if (mode == MatchmakingMode.balanced) {
        remaining.sort((a, b) =>
            b.player.doublesRating.compareTo(a.player.doublesRating));
      } else {
        // Rotating doubles: shuffle within same gamesPlayed tier for variety, then optimize splits
        remaining.shuffle(rng);
      }

      for (var i = 0; i < maxMatches; i++) {
        final quad = remaining.sublist(i * 4, i * 4 + 4);
        final bestSplit = _pickBestDoublesSplit(
          quad: quad,
          mode: mode,
          partnerCounts: partnerCounts,
          opponentCounts: opponentCounts,
          avoidPairKeys: avoidPairKeys,
          rng: rng,
        );
        proposals.add(_buildProposal(
          court: availableCourts[i],
          format: 'doubles',
          teamA: bestSplit.$1,
          teamB: bestSplit.$2,
          partnerCounts: partnerCounts,
          now: now,
        ));
      }
    }

    return MatchmakingResult(
      proposals: proposals,
      waitingQueue: waiting,
    );
  }

  /// Validates a manual match assignment against all mandatory business rules.
  String? validateManualAssignment({
    required String format,
    required Court court,
    required List<SessionPlayer> teamA,
    required List<SessionPlayer> teamB,
    required List<MatchRecord> activeMatches,
  }) {
    if (court.status != CourtStatus.available || court.currentMatchId != null) {
      return '${court.name} is not available.';
    }
    final expectedSize = format == 'singles' ? 1 : 2;
    if (teamA.length != expectedSize || teamB.length != expectedSize) {
      return 'Each team must have exactly $expectedSize player(s) for $format.';
    }

    final all = [...teamA, ...teamB];
    final ids = all.map((e) => e.playerId).toSet();
    if (ids.length != all.length) {
      return 'A player cannot be assigned to both teams or twice in the same match.';
    }

    for (final sp in all) {
      if (!sp.status.isEligibleForMatch) {
        return '${sp.player.fullName} is currently ${sp.status.label} and cannot be assigned.';
      }
    }

    for (final m in activeMatches) {
      if (m.status == 'reserved' || m.status == 'in_progress') {
        final playingIds = {
          ...m.teamAPlayers.map((e) => e.id),
          ...m.teamBPlayers.map((e) => e.id),
        };
        for (final sp in all) {
          if (playingIds.contains(sp.playerId)) {
            return '${sp.player.fullName} is already in an active match.';
          }
        }
      }
    }
    return null;
  }

  /// Returns up to [podCount] upcoming pods of players for multi-pod On-Deck views.
  List<List<SessionPlayer>> previewUpNextPods({
    required PlayingSession session,
    required List<SessionPlayer> sessionPlayers,
    required List<MatchRecord> sessionMatches,
    MatchmakingMode? modeOverride,
    int podCount = 3,
  }) {
    final mode = modeOverride ?? session.matchmakingMode;
    final playersPerMatch = session.format == 'singles' ? 2 : 4;
    final activeIds = <String>{};
    for (final m in sessionMatches) {
      if (m.status == 'reserved' || m.status == 'in_progress') {
        for (final p in m.teamAPlayers) {
          activeIds.add(p.id);
        }
        for (final p in m.teamBPlayers) {
          activeIds.add(p.id);
        }
      }
    }
    final eligible = sessionPlayers.where((sp) {
      if (!sp.status.isEligibleForMatch || activeIds.contains(sp.playerId)) {
        return false;
      }
      return switch (session.category) {
        SessionCategory.mens => sp.player.gender == PlayerGender.male,
        SessionCategory.womens => sp.player.gender == PlayerGender.female,
        _ => true,
      };
    }).toList();

    final ordered = mode == MatchmakingMode.paddleStack
        ? _sortFifoQueue(eligible)
        : _sortFairQueue(eligible);

    final pods = <List<SessionPlayer>>[];
    for (var i = 0; i < podCount; i++) {
      final start = i * playersPerMatch;
      if (start >= ordered.length) break;
      final end = min(start + playersPerMatch, ordered.length);
      final slice = ordered.sublist(start, end);
      if (slice.length == playersPerMatch || i == 0) {
        pods.add(slice);
      }
    }
    return pods;
  }

  /// Returns the next [count] players in queue order for the "Up Next" preview.
  List<SessionPlayer> previewUpNext({
    required PlayingSession session,
    required List<SessionPlayer> sessionPlayers,
    required List<MatchRecord> sessionMatches,
    MatchmakingMode? modeOverride,
  }) {
    final pods = previewUpNextPods(
      session: session,
      sessionPlayers: sessionPlayers,
      sessionMatches: sessionMatches,
      modeOverride: modeOverride,
      podCount: 1,
    );
    return pods.isEmpty ? const [] : pods.first;
  }

  bool _matchesCourtTier(SessionPlayer sp, CourtTier tier, String format) {
    if (tier == CourtTier.open || tier == CourtTier.king) return true;
    final skill = sp.player.skillRating;
    final rating = sp.player.ratingFor(format);
    return switch (tier) {
      CourtTier.beginner => (skill != null && skill < 3.0) ||
          sp.player.initialSkillLevel == SkillLevel.beginner ||
          rating < 1150,
      CourtTier.intermediate => (skill != null && skill >= 3.0 && skill < 3.75) ||
          sp.player.initialSkillLevel == SkillLevel.intermediate ||
          (rating >= 1150 && rating < 1350),
      CourtTier.competitive => (skill != null && skill >= 3.75) ||
          sp.player.initialSkillLevel == SkillLevel.advanced ||
          sp.player.initialSkillLevel == SkillLevel.open ||
          rating >= 1350,
      _ => true,
    };
  }

  MatchmakingResult _generatePerCourtCustom({
    required PlayingSession session,
    required List<Court> allCourts,
    required List<Court> availableCourts,
    required List<SessionPlayer> eligible,
    required List<MatchRecord> sessionMatches,
    required Map<String, int> partnerCounts,
    required Map<String, int> opponentCounts,
    required Set<String> avoidPairKeys,
    required int? effectiveWinCap,
    required int playersPerMatch,
    required DateTime now,
    required Random rng,
  }) {
    final proposals = <ProposedMatch>[];
    final usedIds = <String>{};

    // Process specialized tier courts first so Open courts fill with remaining pool
    final orderedCourts = List<Court>.from(availableCourts)
      ..sort((a, b) {
        final aSpec = a.tier == CourtTier.open ? 1 : 0;
        final bSpec = b.tier == CourtTier.open ? 1 : 0;
        if (aSpec != bSpec) return aSpec.compareTo(bSpec);
        return a.courtNumber.compareTo(b.courtNumber);
      });

    for (final court in orderedCourts) {
      final remaining =
          eligible.where((sp) => !usedIds.contains(sp.playerId)).toList();
      if (remaining.length < playersPerMatch) break;

      var tierPool = remaining
          .where((sp) => _matchesCourtTier(sp, court.tier, session.format))
          .toList();
      if (tierPool.length < playersPerMatch) {
        // Graceful fallback to general pool when tier has fewer than 4 waiting
        tierPool = remaining;
      }

      final courtMode = court.modeOverride ?? session.matchmakingMode;
      final singleResult = generate(
        session: session,
        courts: [court],
        sessionPlayers: tierPool,
        sessionMatches: sessionMatches,
        modeOverride: courtMode,
        maxConsecutiveWins: effectiveWinCap,
        avoidPairKeys: avoidPairKeys,
        nowUtc: now,
        seed: rng.nextInt(1 << 30),
      );
      if (singleResult.proposals.isNotEmpty) {
        final p = singleResult.proposals.first;
        proposals.add(p);
        for (final sp in [...p.teamA, ...p.teamB]) {
          usedIds.add(sp.playerId);
        }
      }
    }

    proposals.sort((a, b) => a.court.courtNumber.compareTo(b.court.courtNumber));
    final waiting = _sortFairQueue(
      eligible.where((sp) => !usedIds.contains(sp.playerId)).toList(),
    );
    return MatchmakingResult(proposals: proposals, waitingQueue: waiting);
  }

  MatchmakingResult _generatePaddleStack({
    required List<Court> availableCourts,
    required List<SessionPlayer> eligible,
    required String format,
    required int playersPerMatch,
    Map<String, int> partnerCounts = const {},
    DateTime? now,
  }) {
    final fifo = _sortFifoQueue(eligible);
    final maxMatches = min(availableCourts.length, fifo.length ~/ playersPerMatch);
    final proposals = <ProposedMatch>[];
    for (var i = 0; i < maxMatches; i++) {
      final chunk = fifo.sublist(i * playersPerMatch, (i + 1) * playersPerMatch);
      if (format == 'singles') {
        proposals.add(_buildProposal(
          court: availableCourts[i],
          format: 'singles',
          teamA: [chunk[0]],
          teamB: [chunk[1]],
          partnerCounts: partnerCounts,
          now: now,
        ));
      } else {
        proposals.add(_buildProposal(
          court: availableCourts[i],
          format: 'doubles',
          teamA: [chunk[0], chunk[1]],
          teamB: [chunk[2], chunk[3]],
          partnerCounts: partnerCounts,
          now: now,
        ));
      }
    }
    return MatchmakingResult(
      proposals: proposals,
      waitingQueue: fifo.sublist(maxMatches * playersPerMatch),
    );
  }

  MatchmakingResult _generateWinnersStay({
    required List<Court> availableCourts,
    required List<SessionPlayer> eligible,
    required List<MatchRecord> sessionMatches,
    required String format,
    required int playersPerMatch,
    int? maxConsecutiveWins,
    Map<String, int> partnerCounts = const {},
    DateTime? now,
  }) {
    final byId = {for (final sp in eligible) sp.playerId: sp};
    final usedIds = <String>{};
    final proposals = <ProposedMatch>[];

    // Latest completed match per court
    final latestByCourt = <String, MatchRecord>{};
    final completed = sessionMatches
        .where((m) => m.status == 'completed' && m.courtId != null && m.winnerSide != null)
        .toList()
      ..sort((a, b) => (b.completedAt ?? DateTime(0))
          .compareTo(a.completedAt ?? DateTime(0)));
    for (final m in completed) {
      latestByCourt.putIfAbsent(m.courtId!, () => m);
    }

    // Count current consecutive wins per player from most recent completed matches
    int consecutiveWinsFor(String playerId) {
      var streak = 0;
      for (final m in completed) {
        final inA = m.teamAPlayers.any((p) => p.id == playerId);
        final inB = m.teamBPlayers.any((p) => p.id == playerId);
        if (!inA && !inB) continue;
        final won = (inA && m.winnerSide == 'A') || (inB && m.winnerSide == 'B');
        if (won) {
          streak++;
        } else {
          break;
        }
      }
      return streak;
    }

    final fifo = _sortFifoQueue(eligible);

    List<SessionPlayer> takeNext(int count) {
      final picked = <SessionPlayer>[];
      for (final sp in fifo) {
        if (picked.length == count) break;
        if (usedIds.contains(sp.playerId)) continue;
        usedIds.add(sp.playerId);
        picked.add(sp);
      }
      return picked;
    }

    for (final court in availableCourts) {
      final prev = latestByCourt[court.id];
      final winnerPlayers = prev == null
          ? <SessionPlayer>[]
          : (prev.winnerSide == 'A' ? prev.teamAPlayers : prev.teamBPlayers)
              .map((p) => byId[p.id])
              .whereType<SessionPlayer>()
              .where((sp) => !usedIds.contains(sp.playerId))
              .where((sp) =>
                  maxConsecutiveWins == null ||
                  consecutiveWinsFor(sp.playerId) < maxConsecutiveWins)
              .toList();

      final expectedTeamSize = format == 'singles' ? 1 : 2;
      if (winnerPlayers.length == expectedTeamSize) {
        for (final w in winnerPlayers) {
          usedIds.add(w.playerId);
        }
        final challengers = takeNext(expectedTeamSize);
        if (challengers.length == expectedTeamSize) {
          if (format == 'singles') {
            proposals.add(_buildProposal(
              court: court,
              format: 'singles',
              teamA: [winnerPlayers[0]],
              teamB: [challengers[0]],
            ));
          } else {
            // Winners stay and split partners against incoming challengers
            proposals.add(_buildProposal(
              court: court,
              format: 'doubles',
              teamA: [winnerPlayers[0], challengers[0]],
              teamB: [winnerPlayers[1], challengers[1]],
            ));
          }
          continue;
        }
      }

      // Otherwise fill fresh from queue
      final fresh = takeNext(playersPerMatch);
      if (fresh.length < playersPerMatch) break;
      if (format == 'singles') {
        proposals.add(_buildProposal(
          court: court,
          format: 'singles',
          teamA: [fresh[0]],
          teamB: [fresh[1]],
        ));
      } else {
        proposals.add(_buildProposal(
          court: court,
          format: 'doubles',
          teamA: [fresh[0], fresh[1]],
          teamB: [fresh[2], fresh[3]],
        ));
      }
    }

    final waiting = fifo.where((sp) => !usedIds.contains(sp.playerId)).toList();
    return MatchmakingResult(proposals: proposals, waitingQueue: waiting);
  }

  MatchmakingResult _generateKingOfCourt({
    required List<Court> courts,
    required List<Court> availableCourts,
    required List<SessionPlayer> eligible,
    required List<MatchRecord> sessionMatches,
    required String format,
    required int playersPerMatch,
    Map<String, int> partnerCounts = const {},
    DateTime? now,
  }) {
    // Court 1 is King Court. Winners from Court N+1 move up to Court N;
    // losers from Court 1 move down to Court 2 or back into the queue.
    final byId = {for (final sp in eligible) sp.playerId: sp};
    final sortedAllCourts = List<Court>.from(courts)
      ..sort((a, b) => a.courtNumber.compareTo(b.courtNumber));
    final courtIndexById = {
      for (var i = 0; i < sortedAllCourts.length; i++) sortedAllCourts[i].id: i,
    };

    final latestByCourt = <String, MatchRecord>{};
    final completed = sessionMatches
        .where((m) => m.status == 'completed' && m.courtId != null && m.winnerSide != null)
        .toList()
      ..sort((a, b) => (b.completedAt ?? DateTime(0))
          .compareTo(a.completedAt ?? DateTime(0)));
    for (final m in completed) {
      latestByCourt.putIfAbsent(m.courtId!, () => m);
    }

    // Build priority list per court index based on previous winners moving up & losers moving down
    final courtBuckets = <int, List<SessionPlayer>>{};
    final assignedIds = <String>{};

    for (final entry in latestByCourt.entries) {
      final idx = courtIndexById[entry.key];
      if (idx == null) continue;
      final m = entry.value;
      final winners = (m.winnerSide == 'A' ? m.teamAPlayers : m.teamBPlayers)
          .map((p) => byId[p.id])
          .whereType<SessionPlayer>()
          .toList();
      final losers = (m.winnerSide == 'A' ? m.teamBPlayers : m.teamAPlayers)
          .map((p) => byId[p.id])
          .whereType<SessionPlayer>()
          .toList();

      final targetWinnerIdx = max(0, idx - 1);
      final targetLoserIdx = idx + 1;

      for (final w in winners) {
        if (assignedIds.add(w.playerId)) {
          courtBuckets.putIfAbsent(targetWinnerIdx, () => []).add(w);
        }
      }
      if (targetLoserIdx < sortedAllCourts.length) {
        for (final l in losers) {
          if (assignedIds.add(l.playerId)) {
            courtBuckets.putIfAbsent(targetLoserIdx, () => []).add(l);
          }
        }
      }
    }

    final fifo = _sortFifoQueue(eligible);
    final remainingQueue =
        fifo.where((sp) => !assignedIds.contains(sp.playerId)).toList();

    final proposals = <ProposedMatch>[];
    final usedFinalIds = <String>{};

    for (final court in availableCourts) {
      final idx = courtIndexById[court.id] ?? 0;
      final bucket = List<SessionPlayer>.from(courtBuckets[idx] ?? []);
      while (bucket.length < playersPerMatch && remainingQueue.isNotEmpty) {
        bucket.add(remainingQueue.removeAt(0));
      }
      if (bucket.length < playersPerMatch) break;

      final selected = bucket.take(playersPerMatch).toList();
      for (final sp in selected) {
        usedFinalIds.add(sp.playerId);
      }

      if (format == 'singles') {
        proposals.add(_buildProposal(
          court: court,
          format: 'singles',
          teamA: [selected[0]],
          teamB: [selected[1]],
        ));
      } else {
        proposals.add(_buildProposal(
          court: court,
          format: 'doubles',
          teamA: [selected[0], selected[2]],
          teamB: [selected[1], selected[3]],
        ));
      }
    }

    final waiting =
        fifo.where((sp) => !usedFinalIds.contains(sp.playerId)).toList();
    return MatchmakingResult(proposals: proposals, waitingQueue: waiting);
  }

  List<SessionPlayer> _sortFifoQueue(List<SessionPlayer> players) {
    final copy = List<SessionPlayer>.from(players);
    copy.sort((a, b) => a.waitingSince.compareTo(b.waitingSince));
    return copy;
  }

  List<SessionPlayer> _sortFairQueue(List<SessionPlayer> players) {
    final copy = List<SessionPlayer>.from(players);
    copy.sort((a, b) {
      final gamesCmp = a.effectiveGames.compareTo(b.effectiveGames);
      if (gamesCmp != 0) return gamesCmp;

      final consecCmp = a.consecutiveGames.compareTo(b.consecutiveGames);
      if (consecCmp != 0) return consecCmp;

      return a.waitingSince.compareTo(b.waitingSince);
    });
    return copy;
  }

  (List<SessionPlayer>, List<SessionPlayer>) _pickBestDoublesSplit({
    required List<SessionPlayer> quad,
    required MatchmakingMode mode,
    required Map<String, int> partnerCounts,
    required Map<String, int> opponentCounts,
    Set<String> avoidPairKeys = const {},
    required Random rng,
  }) {
    final splits = [
      ([quad[0], quad[1]], [quad[2], quad[3]]),
      ([quad[0], quad[2]], [quad[1], quad[3]]),
      ([quad[0], quad[3]], [quad[1], quad[2]]),
    ];

    double bestScore = double.infinity;
    var best = splits.first;

    for (final split in splits) {
      final a = split.$1;
      final b = split.$2;

      final avgA = (a[0].player.doublesRating + a[1].player.doublesRating) / 2.0;
      final avgB = (b[0].player.doublesRating + b[1].player.doublesRating) / 2.0;
      final ratingDiff = (avgA - avgB).abs();

      final repeatPartners =
          (partnerCounts[_pairKey(a[0].playerId, a[1].playerId)] ?? 0) +
              (partnerCounts[_pairKey(b[0].playerId, b[1].playerId)] ?? 0);

      var repeatOpponents = 0;
      for (final pa in a) {
        for (final pb in b) {
          repeatOpponents +=
              opponentCounts[_pairKey(pa.playerId, pb.playerId)] ?? 0;
        }
      }

      // Duo Lock bonus: strongly keep players sharing a partnerGroupId together
      var duoBreakPenalty = 0.0;
      for (final pa in a) {
        if (pa.partnerGroupId == null) continue;
        final partnerOnOtherTeam =
            b.any((pb) => pb.partnerGroupId == pa.partnerGroupId);
        if (partnerOnOtherTeam) duoBreakPenalty += 1000.0;
      }

      // Avoid-pair penalty
      var avoidPenalty = 0.0;
      if (avoidPairKeys.isNotEmpty) {
        if (avoidPairKeys.contains(_pairKey(a[0].playerId, a[1].playerId))) {
          avoidPenalty += 500.0;
        }
        if (avoidPairKeys.contains(_pairKey(b[0].playerId, b[1].playerId))) {
          avoidPenalty += 500.0;
        }
      }

      final baseCost = switch (mode) {
        MatchmakingMode.balanced =>
          ratingDiff * 2.0 + repeatPartners * 30.0 + repeatOpponents * 10.0,
        MatchmakingMode.rotatingDoubles =>
          repeatPartners * 120.0 + repeatOpponents * 35.0 + ratingDiff * 0.4,
        _ => rng.nextDouble(),
      };
      final cost = baseCost + duoBreakPenalty + avoidPenalty;

      if (cost < bestScore) {
        bestScore = cost;
        best = split;
      }
    }

    return best;
  }

  ProposedMatch _buildProposal({
    required Court court,
    required String format,
    required List<SessionPlayer> teamA,
    required List<SessionPlayer> teamB,
    Map<String, int> partnerCounts = const {},
    DateTime? now,
  }) {
    final avgA = teamA.fold<int>(0, (s, p) => s + p.player.ratingFor(format)) /
        teamA.length;
    final avgB = teamB.fold<int>(0, (s, p) => s + p.player.ratingFor(format)) /
        teamB.length;
    var repeats = 0;
    if (teamA.length == 2) {
      repeats += partnerCounts[_pairKey(teamA[0].playerId, teamA[1].playerId)] ?? 0;
    }
    if (teamB.length == 2) {
      repeats += partnerCounts[_pairKey(teamB[0].playerId, teamB[1].playerId)] ?? 0;
    }
    var avgWait = 0;
    if (now != null) {
      final all = [...teamA, ...teamB];
      final totalMins = all.fold<int>(
        0,
        (sum, sp) =>
            sum + max(0, now.difference(sp.waitingSince.toUtc()).inMinutes),
      );
      avgWait = (totalMins / all.length).round();
    }
    return ProposedMatch(
      court: court,
      format: format,
      teamA: teamA,
      teamB: teamB,
      teamAAvgRating: avgA,
      teamBAvgRating: avgB,
      repeatPartners: repeats,
      avgWaitMinutes: avgWait,
    );
  }

  void _recordPairs(List<String> ids, Map<String, int> counts) {
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final key = _pairKey(ids[i], ids[j]);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
  }

  String _pairKey(String id1, String id2) =>
      id1.compareTo(id2) <= 0 ? '$id1|$id2' : '$id2|$id1';
}
