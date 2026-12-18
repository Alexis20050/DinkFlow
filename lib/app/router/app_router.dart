import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/router/main_shell.dart';
import 'package:sheeshaball/features/auth/presentation/auth_controller.dart';
import 'package:sheeshaball/features/auth/presentation/login_screen.dart';
import 'package:sheeshaball/features/auth/presentation/splash_screen.dart';
import 'package:sheeshaball/features/dashboard/presentation/home_screen.dart';
import 'package:sheeshaball/features/history/presentation/history_screen.dart';
import 'package:sheeshaball/features/players/presentation/player_detail_screen.dart';
import 'package:sheeshaball/features/players/presentation/players_screen.dart';
import 'package:sheeshaball/features/rankings/presentation/rankings_screen.dart';
import 'package:sheeshaball/features/sessions/presentation/play_screen.dart';
import 'package:sheeshaball/features/settings/presentation/settings_screen.dart';
import 'package:sheeshaball/features/tournaments/presentation/tournament_detail_screen.dart';
import 'package:sheeshaball/features/tournaments/presentation/tournaments_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final authAsync = ref.watch(authControllerProvider);

  return GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final isLoggingIn = loc == '/login';
      final isSplash = loc == '/splash';
      final isAuthenticated = authAsync.value != null;

      if (authAsync.isLoading) {
        return isSplash ? null : '/splash';
      }

      if (!isAuthenticated) {
        return isLoggingIn ? null : '/login';
      }
      if (isLoggingIn || isSplash) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/players/:id',
        builder: (context, state) => PlayerDetailScreen(
          playerId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/tournaments',
        builder: (context, state) => const TournamentsScreen(),
      ),
      GoRoute(
        path: '/tournaments/:id',
        builder: (context, state) => TournamentDetailScreen(
          tournamentId: state.pathParameters['id']!,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/players',
                builder: (context, state) => const PlayersScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/play',
                builder: (context, state) => const PlayScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rankings',
                builder: (context, state) => const RankingsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                builder: (context, state) => const HistoryScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
