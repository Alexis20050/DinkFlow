import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sheeshaball/core/algorithms/score_validator.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/announcer_service.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/features/dashboard/presentation/home_screen.dart';
import 'package:sheeshaball/features/history/presentation/history_screen.dart';
import 'package:sheeshaball/features/matches/data/matches_repository.dart';
import 'package:sheeshaball/features/matches/presentation/score_entry_sheet.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/players/presentation/players_screen.dart';
import 'package:sheeshaball/features/rankings/data/rankings_repository.dart';
import 'package:sheeshaball/features/rankings/domain/leaderboard_entry.dart';
import 'package:sheeshaball/features/rankings/presentation/rankings_screen.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/court_board_screen.dart';
import 'package:sheeshaball/features/sessions/presentation/create_session_sheet.dart';
import 'package:sheeshaball/features/sessions/presentation/play_screen.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';
import 'package:sheeshaball/features/sessions/presentation/session_recap_screen.dart';
import 'package:sheeshaball/features/settings/presentation/settings_screen.dart';
import 'package:sheeshaball/features/tournaments/data/tournaments_repository.dart';
import 'package:sheeshaball/features/tournaments/domain/tournament_models.dart';
import 'package:sheeshaball/features/tournaments/presentation/tournaments_screen.dart';

class _MockRankingsRepository extends Mock implements RankingsRepository {}

class _MockMatchesRepository extends Mock implements MatchesRepository {}

class _MockTournamentsRepository extends Mock
    implements TournamentsRepository {}

class _FakePlayersNotifier extends PlayersController {
  _FakePlayersNotifier(this._players);
  final List<Player> _players;

  @override
  Future<List<Player>> build() async => _players;
}

class _FakeSessionNotifier extends SessionController {
  _FakeSessionNotifier(this._data);
  SessionStateData _data;
  final List<String> removedCourtIds = [];

  @override
  Future<SessionStateData> build() async => _data;

  @override
  Future<void> removeCourt(Court court) async {
    removedCourtIds.add(court.id);
    _data = SessionStateData(
      session: _data.session,
      courts: _data.courts.where((c) => c.id != court.id).toList(),
      sessionPlayers: _data.sessionPlayers,
      matches: _data.matches,
    );
    state = AsyncData(_data);
  }
}

class _FakeLocalModeNotifier extends LocalModeNotifier {
  @override
  Future<bool> build() async => true;
}

class _FakeSpeechOutput implements SpeechOutput {
  final List<String> spoken = [];
  int stopCount = 0;

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async => stopCount++;
}

void main() {
  final samplePlayers = [
    Player(
      id: 'p1',
      fullName: 'Alex Cruz',
      nickname: 'Al',
      gender: PlayerGender.male,
      initialSkillLevel: SkillLevel.intermediate,
      isArchived: false,
      registeredAt: DateTime.utc(2026, 1, 1),
    ),
    Player(
      id: 'p2',
      fullName: 'Bea Reyes',
      gender: PlayerGender.female,
      initialSkillLevel: SkillLevel.intermediate,
      isArchived: false,
      registeredAt: DateTime.utc(2026, 1, 2),
    ),
    Player(
      id: 'p3',
      fullName: 'Carlo Lim',
      gender: PlayerGender.male,
      initialSkillLevel: SkillLevel.advanced,
      isArchived: false,
      registeredAt: DateTime.utc(2026, 1, 3),
    ),
    Player(
      id: 'p4',
      fullName: 'Dana Sy',
      gender: PlayerGender.female,
      initialSkillLevel: SkillLevel.beginner,
      isArchived: false,
      registeredAt: DateTime.utc(2026, 1, 4),
    ),
  ];

  testWidgets('HomeScreen displays club name, Start CTA, and quick actions',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'sheeshaball_club_name': 'Sunset Pickleball Club',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
          activeSessionProvider.overrideWith(
            () => _FakeSessionNotifier(const SessionStateData()),
          ),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sunset Pickleball Club'), findsOneWidget);
    expect(find.text('Start New Session'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Tournaments & Brackets'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tournaments & Brackets'), findsOneWidget);
    expect(find.byTooltip('Tournaments'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('CreateSessionSheet renders cleanly at 360px width',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
          activeSessionProvider.overrideWith(
            () => _FakeSessionNotifier(const SessionStateData()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: CreateSessionSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start New Queue Session'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Start Session'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Start Session'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ScoreEntrySheet validates win-by-2, supports undo and submit',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    List<GameScoreInput>? savedGames;
    String? savedKey;

    final match = MatchRecord(
      id: 'm1',
      format: 'doubles',
      isRanked: false,
      status: 'in_progress',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAScore: 0,
      teamBScore: 0,
      teamAPlayers: [samplePlayers[0], samplePlayers[1]],
      teamBPlayers: [samplePlayers[2], samplePlayers[3]],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ScoreEntrySheet(
              match: match,
              onCompleted: (games, status, winnerSide, walkover, idempKey) async {
                savedGames = games;
                savedKey = idempKey;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Set 11 for both teams -> 11-11 tie should fail validation
    final set11Buttons = find.text('Set 11');
    expect(set11Buttons, findsNWidgets(2));
    await tester.tap(set11Buttons.at(0));
    await tester.pump();
    await tester.tap(set11Buttons.at(1));
    await tester.pump();
    await tester.tap(find.text('Save Final Score'));
    await tester.pump();

    expect(savedGames, isNull);

    // Undo Team B back to 0, then submit 11-0 (valid!)
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    await tester.tap(find.text('Save Final Score'));
    await tester.pumpAndSettle();

    expect(savedGames, isNotNull);
    expect(savedGames!.first.teamAScore, 11);
    expect(savedGames!.first.teamBScore, 0);
    expect(savedKey, isNotEmpty);
  });

  testWidgets('ScoreEntrySheet numeric prompt dialog disposes safely',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final match = MatchRecord(
      id: 'm2',
      format: 'singles',
      isRanked: false,
      status: 'in_progress',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAScore: 0,
      teamBScore: 0,
      teamAPlayers: [samplePlayers[0]],
      teamBPlayers: [samplePlayers[1]],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: ScoreEntrySheet(match: match)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('0').first);
    await tester.pumpAndSettle();
    expect(find.text('Team A Score'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '9');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();

    expect(find.text('9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'SettingsScreen edits club name, switches theme, and handles invalid backup JSON',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localModeProvider.overrideWith(_FakeLocalModeNotifier.new),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Edit Club Name
    await tester.tap(find.text('Club / Group Name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dink Kings');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Dink Kings'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('sheeshaball_club_name'), 'Dink Kings');

    // Theme Mode switch
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(prefs.getString('sheeshaball_theme_mode'), 'dark');

    // Restore from Backup with invalid JSON
    await tester.scrollUntilVisible(
      find.text('Restore from Backup'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Restore from Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore from Backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '{not valid json');
    await tester.tap(find.text('Restore'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Restore failed:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RankingsScreen caches future while searching', (tester) async {
    final mockRepo = _MockRankingsRepository();
    when(
      () => mockRepo.fetchLeaderboard(
        format: any(named: 'format'),
        period: any(named: 'period'),
        sessionId: any(named: 'sessionId'),
        minMatches: any(named: 'minMatches'),
      ),
    ).thenAnswer(
      (_) async => const [
        LeaderboardEntry(
          playerId: 'p1',
          fullName: 'Alex Cruz',
          rating: 1250,
          highestRating: 1250,
          rankedMatchesPlayed: 5,
          matchesPlayed: 5,
          wins: 4,
          losses: 1,
          winPercentage: 80,
          recentForm: 'WWLWW',
          currentStreak: 2,
        ),
        LeaderboardEntry(
          playerId: 'p2',
          fullName: 'Bea Reyes',
          rating: 1180,
          highestRating: 1200,
          rankedMatchesPlayed: 4,
          matchesPlayed: 4,
          wins: 2,
          losses: 2,
          winPercentage: 50,
          recentForm: 'WLWL',
          currentStreak: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rankingsRepositoryProvider.overrideWithValue(mockRepo),
          activeSessionProvider.overrideWith(
            () => _FakeSessionNotifier(const SessionStateData()),
          ),
        ],
        child: const MaterialApp(home: RankingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alex Cruz'), findsOneWidget);
    expect(find.text('Bea Reyes'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'alex');
    await tester.pumpAndSettle();

    expect(find.text('Alex Cruz'), findsOneWidget);
    expect(find.text('Bea Reyes'), findsNothing);

    // Ensure typing in search did NOT re-trigger fetchLeaderboard
    verify(
      () => mockRepo.fetchLeaderboard(
        format: any(named: 'format'),
        period: any(named: 'period'),
        sessionId: any(named: 'sessionId'),
        minMatches: any(named: 'minMatches'),
      ),
    ).called(1);
  });

  testWidgets('TournamentsScreen create sheet renders cleanly at 360px width',
      (tester) async {
    final mockRepo = _MockTournamentsRepository();
    when(() => mockRepo.fetchTournaments())
        .thenAnswer((_) async => const <TournamentSummary>[]);

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tournamentsRepositoryProvider.overrideWithValue(mockRepo),
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
        ],
        child: const MaterialApp(home: TournamentsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Tournament'));
    await tester.pumpAndSettle();

    expect(find.text('Create Tournament'), findsOneWidget);
    expect(find.text('Generate Tournament'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HistoryScreen shows snackbar when exporting empty history',
      (tester) async {
    final mockRepo = _MockMatchesRepository();
    when(() => mockRepo.fetchMatchHistory(limit: any(named: 'limit')))
        .thenAnswer((_) async => const <MatchRecord>[]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          matchesRepositoryProvider.overrideWithValue(mockRepo),
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
        ],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No completed matches yet'), findsOneWidget);
    await tester.tap(find.byTooltip('Export CSV / JSON'));
    await tester.pumpAndSettle();
    expect(find.text('No matches to export yet.'), findsOneWidget);
  });

  testWidgets('ScoreEntrySheet Quick Winner + Deploy Next Pod works in 1 tap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var deployedNext = false;
    String? quickWinner;

    final match = MatchRecord(
      id: 'm_quick',
      format: 'doubles',
      isRanked: false,
      status: 'in_progress',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAScore: 0,
      teamBScore: 0,
      teamAPlayers: [samplePlayers[0], samplePlayers[1]],
      teamBPlayers: [samplePlayers[2], samplePlayers[3]],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ScoreEntrySheet(
              match: match,
              nextCourtLabel: 'Court 1',
              onCompleted: (games, status, winnerSide, walkover, idempKey) async {
                quickWinner = winnerSide;
              },
              onCompletedAndDeployNext: () async {
                deployedNext = true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Team A Won'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Team A Won'));
    await tester.pumpAndSettle();

    expect(quickWinner, 'A');
    expect(deployedNext, isTrue);
  });

  testWidgets('SessionRecapScreen renders MVP awards and Playoff CTA cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.utc(2026, 12, 22, 12, 0);
    final session = PlayingSession(
      id: 's_recap',
      name: 'Sunday Night Mix',
      status: 'completed',
      format: 'doubles',
      isRanked: false,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      startedAt: now,
    );
    final match = MatchRecord(
      id: 'm_r1',
      sessionId: 's_recap',
      format: 'doubles',
      isRanked: false,
      status: 'completed',
      winnerSide: 'A',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      teamAScore: 11,
      teamBScore: 6,
      completedAt: now,
      teamAPlayers: [samplePlayers[0], samplePlayers[1]],
      teamBPlayers: [samplePlayers[2], samplePlayers[3]],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: SessionRecapScreen(
            data: SessionStateData(
              session: session,
              matches: [match],
              sessionPlayers: samplePlayers
                  .map(
                    (p) => SessionPlayer(
                      id: 'sp_${p.id}',
                      sessionId: 's_recap',
                      playerId: p.id,
                      player: p,
                      status: SessionAttendanceStatus.available,
                      waitingSince: now,
                      gamesPlayed: 1,
                      consecutiveGames: 1,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SESSION MVP'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Launch Playoff Bracket from Top Players'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Launch Playoff Bracket from Top Players'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CourtBoardScreen renders multi-pod TV Board cleanly at 1280x720',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.utc(2026, 12, 22, 12, 0);
    final session = PlayingSession(
      id: 's_tv',
      name: 'TV Board Open Play',
      status: 'active',
      format: 'doubles',
      isRanked: false,
      matchmakingMode: MatchmakingMode.paddleStack,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      joinCode: 'DINK42',
      startedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeSessionProvider.overrideWith(
            () => _FakeSessionNotifier(
              SessionStateData(
                session: session,
                courts: const [
                  Court(
                    id: 'c1',
                    sessionId: 's_tv',
                    courtNumber: 1,
                    name: 'Court 1',
                    status: CourtStatus.available,
                    tier: CourtTier.competitive,
                  ),
                ],
                sessionPlayers: samplePlayers
                    .map(
                      (p) => SessionPlayer(
                        id: 'sp_${p.id}',
                        sessionId: 's_tv',
                        playerId: p.id,
                        player: p,
                        status: SessionAttendanceStatus.available,
                        waitingSince: now,
                        gamesPlayed: 0,
                        consecutiveGames: 0,
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: CourtBoardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CODE: DINK42'), findsOneWidget);
    expect(find.text('SCAN TO JOIN'), findsOneWidget);
    expect(find.text('ON DECK'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('StarRatingHelper maps internal ratings and balance labels cleanly', () {
    expect(StarRatingHelper.starsFromElo(950), 2.0);
    expect(StarRatingHelper.starsFromElo(1200), 3.0);
    expect(StarRatingHelper.starsFromElo(1300), 3.5);
    expect(StarRatingHelper.starsFromElo(1400), 4.0);
    expect(StarRatingHelper.starsFromElo(1650), 5.0);
    expect(
      StarRatingHelper.starsForPlayer(
        elo: 1200,
        explicitSkillRating: 4.0,
        rankedMatchesPlayed: 0,
      ),
      4.0,
    );
    expect(StarRatingHelper.balanceLabel(20), 'Even Match');
    expect(StarRatingHelper.balanceLabel(75), 'Close Match');
    expect(StarRatingHelper.balanceLabel(150), 'Mixed Skill');
  });

  test('AnnouncerService speaks via SpeechOutput when ON and stops when muted',
      () async {
    final fakeSpeech = _FakeSpeechOutput();
    final container = ProviderContainer(
      overrides: [speechOutputProvider.overrideWithValue(fakeSpeech)],
    );
    addTearDown(container.dispose);

    final announcer = container.read(announcerServiceProvider);
    await announcer.announceCourtCall(
      courtName: 'Court 1',
      teamALabel: 'Alex & Bea',
      teamBLabel: 'Carlo & Dana',
    );
    expect(fakeSpeech.spoken, hasLength(1));
    expect(fakeSpeech.spoken.first, contains('Court 1: Alex & Bea versus Carlo & Dana.'));

    final nextMode = container.read(announcerModeProvider.notifier).toggle();
    expect(nextMode, AnnouncerMode.muted);
    await announcer.announceToggle(nextMode);
    expect(fakeSpeech.stopCount, 1);

    await announcer.announceCourtCall(
      courtName: 'Court 2',
      teamALabel: 'A',
      teamBLabel: 'B',
    );
    // Still 1 because muted
    expect(fakeSpeech.spoken, hasLength(1));
  });

  testWidgets('PlayersScreen Add Friend sheet shows clean 5-Star Picker at 360px',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
        ],
        child: const MaterialApp(home: PlayersScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add Player'));
    await tester.pumpAndSettle();

    expect(find.text('Skill Rating'), findsOneWidget);
    expect(find.text('★ 3.5'), findsOneWidget);
    expect(find.text('Skill Tier'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PlayScreen deletes unoccupied court cleanly at 360px width',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = PlayingSession(
      id: 's_del',
      name: 'Live Delete Court',
      status: 'active',
      format: 'doubles',
      isRanked: false,
      matchmakingMode: MatchmakingMode.rotatingDoubles,
      partnerMode: 'rotating',
      targetScore: 11,
      winByTwo: true,
      bestOf: 1,
      restPeriodMinutes: 0,
      feeMode: SessionFeeMode.courtRent,
      courtRentRate: 400,
      sessionHours: 2.0,
      startedAt: DateTime.utc(2026, 12, 24, 9, 0),
    );
    final notifier = _FakeSessionNotifier(
      SessionStateData(
        session: session,
        courts: const [
          Court(
            id: 'c1',
            sessionId: 's_del',
            courtNumber: 1,
            name: 'Court 1',
            status: CourtStatus.available,
            tier: CourtTier.competitive,
          ),
          Court(
            id: 'c2',
            sessionId: 's_del',
            courtNumber: 2,
            name: 'Court 2',
            status: CourtStatus.available,
          ),
        ],
        sessionPlayers: samplePlayers
            .map(
              (p) => SessionPlayer(
                id: 'sp_${p.id}',
                sessionId: 's_del',
                playerId: p.id,
                player: p,
                status: SessionAttendanceStatus.available,
                waitingSince: DateTime.utc(2026, 12, 24, 9, 0),
                gamesPlayed: 0,
                consecutiveGames: 0,
              ),
            )
            .toList(),
        matches: const [],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeSessionProvider.overrideWith(() => notifier),
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
        ],
        child: const MaterialApp(home: PlayScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Court 1'), findsOneWidget);
    expect(find.text('Court 2'), findsOneWidget);
    expect(find.byTooltip('Delete Court'), findsNWidgets(2));

    // Delete Court 2 via card icon + confirm dialog
    await tester.tap(find.byTooltip('Delete Court').last);
    await tester.pumpAndSettle();
    expect(find.text('Delete Court 2?'), findsOneWidget);
    expect(find.textContaining('automatically recalculate for 1 court'),
        findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(notifier.removedCourtIds, ['c2']);
    expect(find.text('Court 2'), findsNothing);
    // Only 1 court remains -> direct delete icon hidden
    expect(find.byTooltip('Delete Court'), findsNothing);
    // Quick action strip & mobile section switcher render cleanly
    expect(find.text('TV Board'), findsOneWidget);
    expect(find.text('Queue (4)'), findsOneWidget);
    await tester.tap(find.text('Queue (4)'));
    await tester.pumpAndSettle();
    expect(find.text('Paddle Stack (4 Waiting)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'RankingsScreen renders Top-3 Podium cleanly at 360px and HistoryScreen groups/filters by date',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final mockRankings = _MockRankingsRepository();
    when(
      () => mockRankings.fetchLeaderboard(
        format: any(named: 'format'),
        period: any(named: 'period'),
        sessionId: any(named: 'sessionId'),
        minMatches: any(named: 'minMatches'),
      ),
    ).thenAnswer(
      (_) async => const [
        LeaderboardEntry(
          playerId: 'p1',
          fullName: 'Alex Cruz',
          nickname: 'Al',
          rating: 1450,
          highestRating: 1480,
          matchesPlayed: 10,
          rankedMatchesPlayed: 10,
          wins: 8,
          losses: 2,
          winPercentage: 80,
          currentStreak: 2,
          recentForm: 'WWLWW',
        ),
        LeaderboardEntry(
          playerId: 'p2',
          fullName: 'Bea Reyes',
          nickname: null,
          rating: 1380,
          highestRating: 1400,
          matchesPlayed: 10,
          rankedMatchesPlayed: 10,
          wins: 7,
          losses: 3,
          winPercentage: 70,
          currentStreak: 3,
          recentForm: 'WLWWW',
        ),
        LeaderboardEntry(
          playerId: 'p3',
          fullName: 'Carlo Lim',
          nickname: null,
          rating: 1310,
          highestRating: 1350,
          matchesPlayed: 10,
          rankedMatchesPlayed: 10,
          wins: 6,
          losses: 4,
          winPercentage: 60,
          currentStreak: 1,
          recentForm: 'WWLLW',
        ),
        LeaderboardEntry(
          playerId: 'p4',
          fullName: 'Dana Sy',
          nickname: null,
          rating: 1220,
          highestRating: 1260,
          matchesPlayed: 8,
          rankedMatchesPlayed: 8,
          wins: 3,
          losses: 5,
          winPercentage: 38,
          currentStreak: -2,
          recentForm: 'LLWLL',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rankingsRepositoryProvider.overrideWithValue(mockRankings),
          activeSessionProvider
              .overrideWith(() => _FakeSessionNotifier(const SessionStateData())),
        ],
        child: const MaterialApp(home: RankingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#2'), findsOneWidget);
    expect(find.text('#3'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HistoryScreen groups by date and filters by player at 360px',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final mockMatches = _MockMatchesRepository();
    final now = DateTime.now().toUtc();
    when(() => mockMatches.fetchMatchHistory()).thenAnswer(
      (_) async => [
        MatchRecord(
          id: 'hm1',
          format: 'doubles',
          isRanked: true,
          status: 'completed',
          targetScore: 11,
          winByTwo: true,
          bestOf: 1,
          teamAScore: 11,
          teamBScore: 7,
          winnerSide: 'A',
          completedAt: now,
          teamAPlayers: [samplePlayers[0], samplePlayers[1]],
          teamBPlayers: [samplePlayers[2], samplePlayers[3]],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          matchesRepositoryProvider.overrideWithValue(mockMatches),
          playersProvider.overrideWith(() => _FakePlayersNotifier(samplePlayers)),
        ],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('11 – 7'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Nonexistent');
    await tester.pumpAndSettle();
    expect(find.text('No matching games'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
