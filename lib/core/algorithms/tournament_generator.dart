import 'dart:math';

class TournamentCompetitor {
  const TournamentCompetitor({
    required this.teamId,
    required this.name,
    required this.playerIds,
    required this.averageRating,
  });

  final String teamId;
  final String name;
  final List<String> playerIds;
  final double averageRating;
}

class GeneratedBracketNode {
  const GeneratedBracketNode({
    required this.roundNumber,
    required this.matchIndex,
    this.isThirdPlace = false,
    this.bracketSide = 'winners',
    this.teamAId,
    this.teamBId,
    this.isBye = false,
    this.winnerTeamId,
    this.nextRoundNumber,
    this.nextMatchIndex,
    this.nextSlot,
    this.loserNextRoundNumber,
    this.loserNextMatchIndex,
    this.loserNextSlot,
  });

  final int roundNumber;
  final int matchIndex;
  final bool isThirdPlace;
  final String bracketSide; // winners | losers | finals
  final String? teamAId;
  final String? teamBId;
  final bool isBye;
  final String? winnerTeamId;
  final int? nextRoundNumber;
  final int? nextMatchIndex;
  final String? nextSlot;
  final int? loserNextRoundNumber;
  final int? loserNextMatchIndex;
  final String? loserNextSlot;
}

class GeneratedMixerMatch {
  const GeneratedMixerMatch({
    required this.roundNumber,
    required this.teamAPlayerIds,
    required this.teamBPlayerIds,
  });

  final int roundNumber;
  final List<String> teamAPlayerIds;
  final List<String> teamBPlayerIds;
}

class GeneratedRoundRobinPairing {
  const GeneratedRoundRobinPairing({
    required this.roundNumber,
    required this.teamAId,
    required this.teamBId,
  });

  final int roundNumber;
  final String teamAId;
  final String teamBId;
}

class RoundRobinStanding {
  const RoundRobinStanding({
    required this.teamId,
    required this.name,
    required this.wins,
    required this.losses,
    required this.pointsFor,
    required this.pointsAgainst,
    this.manualOrder,
  });

  final String teamId;
  final String name;
  final int wins;
  final int losses;
  final int pointsFor;
  final int pointsAgainst;
  final int? manualOrder;

  int get pointDiff => pointsFor - pointsAgainst;
}

class TournamentGenerator {
  const TournamentGenerator();

  List<TournamentCompetitor> seedCompetitors(
    List<TournamentCompetitor> competitors, {
    required String seedingMode,
    int? seed,
  }) {
    final list = List<TournamentCompetitor>.from(competitors);
    if (seedingMode == 'rating') {
      list.sort((a, b) => b.averageRating.compareTo(a.averageRating));
    } else if (seedingMode == 'random') {
      list.shuffle(seed != null ? Random(seed) : Random());
    }
    return list;
  }

  /// Generates a complete Single Elimination bracket for arbitrary competitor
  /// counts >= 2, automatically placing byes in Round 1 for top seeds.
  List<GeneratedBracketNode> generateSingleElimination(
    List<TournamentCompetitor> seeded, {
    bool hasThirdPlace = false,
  }) {
    if (seeded.length < 2) {
      throw ArgumentError('At least 2 competitors are required.');
    }

    var bracketSize = 2;
    var rounds = 1;
    while (bracketSize < seeded.length) {
      bracketSize *= 2;
      rounds++;
    }

    final seedOrder = _standardSeedOrder(bracketSize);
    final slots = List<String?>.filled(bracketSize, null);
    for (var i = 0; i < bracketSize; i++) {
      final seedIdx = seedOrder[i] - 1;
      if (seedIdx < seeded.length) {
        slots[i] = seeded[seedIdx].teamId;
      }
    }

    final nodes = <GeneratedBracketNode>[];
    final firstRoundMatches = bracketSize ~/ 2;

    // Build Round 1
    final round1Winners = List<String?>.filled(firstRoundMatches, null);
    for (var i = 0; i < firstRoundMatches; i++) {
      final a = slots[i * 2];
      final b = slots[i * 2 + 1];
      final isBye = a == null || b == null;
      final byeWinner = isBye ? (a ?? b) : null;
      round1Winners[i] = byeWinner;

      nodes.add(GeneratedBracketNode(
        roundNumber: 1,
        matchIndex: i,
        teamAId: a,
        teamBId: b,
        isBye: isBye,
        winnerTeamId: byeWinner,
        nextRoundNumber: rounds > 1 ? 2 : null,
        nextMatchIndex: rounds > 1 ? i ~/ 2 : null,
        nextSlot: rounds > 1 ? (i.isEven ? 'A' : 'B') : null,
      ));
    }

    // Build Rounds 2..rounds, propagating Round 1 bye winners into Round 2
    var prevMatches = firstRoundMatches;
    for (var r = 2; r <= rounds; r++) {
      final count = prevMatches ~/ 2;
      for (var i = 0; i < count; i++) {
        String? teamA;
        String? teamB;
        if (r == 2) {
          teamA = round1Winners[i * 2];
          teamB = round1Winners[i * 2 + 1];
        }
        nodes.add(GeneratedBracketNode(
          roundNumber: r,
          matchIndex: i,
          teamAId: teamA,
          teamBId: teamB,
          nextRoundNumber: r < rounds ? r + 1 : null,
          nextMatchIndex: r < rounds ? i ~/ 2 : null,
          nextSlot: r < rounds ? (i.isEven ? 'A' : 'B') : null,
        ));
      }
      prevMatches = count;
    }

    if (hasThirdPlace && rounds >= 2) {
      nodes.add(GeneratedBracketNode(
        roundNumber: rounds,
        matchIndex: 1,
        isThirdPlace: true,
      ));
    }

    return nodes;
  }

  /// Generates all unique Round Robin pairings using the circle method.
  List<GeneratedRoundRobinPairing> generateRoundRobin(
    List<TournamentCompetitor> competitors,
  ) {
    if (competitors.length < 2) {
      throw ArgumentError('At least 2 competitors are required.');
    }

    final ids = competitors.map((c) => c.teamId).toList();
    if (ids.length.isOdd) {
      ids.add('__BYE__');
    }

    final n = ids.length;
    final numRounds = n - 1;
    final half = n ~/ 2;
    final pairings = <GeneratedRoundRobinPairing>[];

    final rotating = List<String>.from(ids);
    for (var r = 1; r <= numRounds; r++) {
      for (var i = 0; i < half; i++) {
        final a = rotating[i];
        final b = rotating[n - 1 - i];
        if (a != '__BYE__' && b != '__BYE__') {
          pairings.add(GeneratedRoundRobinPairing(
            roundNumber: r,
            teamAId: a,
            teamBId: b,
          ));
        }
      }
      // Rotate all except index 0
      final last = rotating.removeLast();
      rotating.insert(1, last);
    }

    return pairings;
  }

  /// Sorts Round Robin standings by:
  /// 1. Wins, 2. Head-to-head (when 2 tied teams played), 3. Point diff,
  /// 4. Points scored, 5. Manual order.
  List<RoundRobinStanding> sortRoundRobinStandings(
    List<RoundRobinStanding> standings, {
    Map<String, String>? headToHeadWinnerByPair,
  }) {
    final copy = List<RoundRobinStanding>.from(standings);
    copy.sort((a, b) {
      final w = b.wins.compareTo(a.wins);
      if (w != 0) return w;

      if (headToHeadWinnerByPair != null) {
        final key = a.teamId.compareTo(b.teamId) <= 0
            ? '${a.teamId}|${b.teamId}'
            : '${b.teamId}|${a.teamId}';
        final h2h = headToHeadWinnerByPair[key];
        if (h2h == a.teamId) return -1;
        if (h2h == b.teamId) return 1;
      }

      final diff = b.pointDiff.compareTo(a.pointDiff);
      if (diff != 0) return diff;

      final pf = b.pointsFor.compareTo(a.pointsFor);
      if (pf != 0) return pf;

      return (a.manualOrder ?? 999).compareTo(b.manualOrder ?? 999);
    });
    return copy;
  }

  /// Generates a complete Double Elimination bracket (Winners Bracket +
  /// Losers Bracket + Grand Finals) for >= 2 competitors.
  List<GeneratedBracketNode> generateDoubleElimination(
    List<TournamentCompetitor> seeded,
  ) {
    if (seeded.length < 2) {
      throw ArgumentError('At least 2 competitors are required.');
    }
    // For 2 competitors, Grand Finals is a single match (or best-of-3).
    if (seeded.length == 2) {
      return [
        GeneratedBracketNode(
          roundNumber: 1,
          matchIndex: 0,
          bracketSide: 'finals',
          teamAId: seeded[0].teamId,
          teamBId: seeded[1].teamId,
        ),
      ];
    }

    final winnersNodes = generateSingleElimination(seeded);
    final winnersMaxRound = winnersNodes
        .map((n) => n.roundNumber)
        .reduce((a, b) => a > b ? a : b);

    // Losers bracket has (winnersMaxRound - 1) * 2 rounds, offset after winnersMaxRound
    final losersRoundOffset = winnersMaxRound;
    final losersRoundsCount = (winnersMaxRound - 1) * 2;
    final grandFinalsRound = losersRoundOffset + losersRoundsCount + 1;

    final allNodes = <GeneratedBracketNode>[];

    // Map winners nodes and wire losers drop-down destinations
    for (final w in winnersNodes) {
      final isWinnersFinal = w.roundNumber == winnersMaxRound;
      int? loserRound;
      int? loserMatch;
      String? loserSlot;

      if (w.roundNumber == 1) {
        loserRound = losersRoundOffset + 1;
        loserMatch = w.matchIndex ~/ 2;
        loserSlot = w.matchIndex.isEven ? 'A' : 'B';
      } else {
        // Losers from Winners Round R (R >= 2) drop into Losers Round (R-1)*2
        loserRound = losersRoundOffset + (w.roundNumber - 1) * 2;
        loserMatch = w.matchIndex;
        loserSlot = 'B';
      }

      allNodes.add(GeneratedBracketNode(
        roundNumber: w.roundNumber,
        matchIndex: w.matchIndex,
        bracketSide: 'winners',
        teamAId: w.teamAId,
        teamBId: w.teamBId,
        isBye: w.isBye,
        winnerTeamId: w.winnerTeamId,
        nextRoundNumber: isWinnersFinal ? grandFinalsRound : w.nextRoundNumber,
        nextMatchIndex: isWinnersFinal ? 0 : w.nextMatchIndex,
        nextSlot: isWinnersFinal ? 'A' : w.nextSlot,
        loserNextRoundNumber: loserRound,
        loserNextMatchIndex: loserMatch,
        loserNextSlot: loserSlot,
      ));
    }

    // Build Losers Bracket rounds
    var currentMatchCount =
        winnersNodes.where((n) => n.roundNumber == 1).length ~/ 2;
    for (var lr = 1; lr <= losersRoundsCount; lr++) {
      final globalRound = losersRoundOffset + lr;
      final isFinalLoserRound = lr == losersRoundsCount;
      final nextGlobalRound =
          isFinalLoserRound ? grandFinalsRound : globalRound + 1;

      for (var m = 0; m < currentMatchCount; m++) {
        final nextMatchIdx = isFinalLoserRound
            ? 0
            : (lr.isOdd ? m : m ~/ 2);
        final nextSlot = isFinalLoserRound
            ? 'B'
            : (lr.isOdd ? 'A' : (m.isEven ? 'A' : 'B'));

        allNodes.add(GeneratedBracketNode(
          roundNumber: globalRound,
          matchIndex: m,
          bracketSide: 'losers',
          nextRoundNumber: nextGlobalRound,
          nextMatchIndex: nextMatchIdx,
          nextSlot: nextSlot,
        ));
      }

      // Halve match count after even losers rounds
      if (lr.isEven && currentMatchCount > 1) {
        currentMatchCount = currentMatchCount ~/ 2;
      }
    }

    // Grand Finals node
    allNodes.add(GeneratedBracketNode(
      roundNumber: grandFinalsRound,
      matchIndex: 0,
      bracketSide: 'finals',
    ));

    return allNodes;
  }

  /// Generates a Rotating-Partner Doubles Round Robin (individual mixer)
  /// for >= 4 individual competitors, minimizing repeat partners.
  List<GeneratedMixerMatch> generateRotatingPartnerRoundRobin(
    List<TournamentCompetitor> players,
  ) {
    if (players.length < 4) {
      throw ArgumentError(
        'At least 4 individual players are required for rotating-partner doubles.',
      );
    }

    final ids = players.map((p) => p.teamId).toList();
    if (ids.length.isOdd) {
      ids.add('__BYE__');
    }
    final n = ids.length;
    final rounds = n - 1;
    final rotated = List<String>.from(ids);
    final matches = <GeneratedMixerMatch>[];

    for (var r = 1; r <= rounds; r++) {
      final active = rotated.where((id) => id != '__BYE__').toList();
      final matchCount = active.length ~/ 4;
      for (var m = 0; m < matchCount; m++) {
        final base = m * 4;
        matches.add(GeneratedMixerMatch(
          roundNumber: r,
          teamAPlayerIds: [active[base], active[base + 3]],
          teamBPlayerIds: [active[base + 1], active[base + 2]],
        ));
      }
      final last = rotated.removeLast();
      rotated.insert(1, last);
    }
    return matches;
  }

  List<int> _standardSeedOrder(int size) {
    var order = [1, 2];
    var currentSize = 2;
    while (currentSize < size) {
      final nextSize = currentSize * 2;
      final next = <int>[];
      for (final s in order) {
        next.add(s);
        next.add(nextSize + 1 - s);
      }
      order = next;
      currentSize = nextSize;
    }
    return order;
  }
}

class KingOfCourtState {
  const KingOfCourtState({
    required this.courtAssignments,
    required this.waitingQueue,
    required this.winsByTeam,
  });

  /// Each entry is (teamAId, teamBId) or null if fewer than 2 teams available.
  final List<(String, String)?> courtAssignments;
  final List<String> waitingQueue;
  final Map<String, int> winsByTeam;

  factory KingOfCourtState.initial({
    required List<String> teamIds,
    required int courtCount,
  }) {
    final assignments = <(String, String)?>[];
    var idx = 0;
    for (var c = 0; c < courtCount; c++) {
      if (idx + 1 < teamIds.length) {
        assignments.add((teamIds[idx], teamIds[idx + 1]));
        idx += 2;
      } else {
        assignments.add(null);
      }
    }
    return KingOfCourtState(
      courtAssignments: assignments,
      waitingQueue: teamIds.sublist(idx),
      winsByTeam: {for (final id in teamIds) id: 0},
    );
  }

  /// Rotates courts after [courtIndex] finishes with [winnerSide] ('A' or 'B').
  /// Winners stay (or move up toward Court 1 when a lower court finishes and
  /// Court 1's challenger slot is open); losers go to the back of the queue.
  KingOfCourtState recordResult({
    required int courtIndex,
    required String winnerSide,
  }) {
    final pair = courtAssignments[courtIndex];
    if (pair == null) return this;

    final winnerId = winnerSide == 'A' ? pair.$1 : pair.$2;
    final loserId = winnerSide == 'A' ? pair.$2 : pair.$1;

    final nextWins = Map<String, int>.from(winsByTeam);
    nextWins[winnerId] = (nextWins[winnerId] ?? 0) + 1;

    final nextQueue = List<String>.from(waitingQueue)..add(loserId);
    final nextAssignments = List<(String, String)?>.from(courtAssignments);

    // Winner stays on this court; pull next challenger from front of queue
    final nextChallenger = nextQueue.isNotEmpty ? nextQueue.removeAt(0) : null;
    if (nextChallenger != null) {
      nextAssignments[courtIndex] = (winnerId, nextChallenger);
    } else {
      nextAssignments[courtIndex] = null;
    }

    return KingOfCourtState(
      courtAssignments: nextAssignments,
      waitingQueue: nextQueue,
      winsByTeam: nextWins,
    );
  }
}
