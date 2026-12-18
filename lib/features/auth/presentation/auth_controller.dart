import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/features/auth/data/auth_repository.dart';
import 'package:sheeshaball/features/auth/domain/organizer_profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final authControllerProvider =
    AsyncNotifierProvider<AuthController, OrganizerProfile?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<OrganizerProfile?> {
  StreamSubscription<AuthState>? _sub;

  @override
  Future<OrganizerProfile?> build() async {
    final isLocal = await ref.watch(localModeProvider.future);
    if (isLocal) {
      _sub?.cancel();
      return const OrganizerProfile(
        userId: 'local_organizer',
        displayName: 'Offline Mode (Local)',
        email: 'Saved on this phone',
        isActive: true,
      );
    }

    final repo = ref.watch(authRepositoryProvider);

    _sub?.cancel();
    _sub = repo.onAuthStateChange.listen((authState) async {
      if (authState.event == AuthChangeEvent.signedOut) {
        state = const AsyncData(null);
      } else if (authState.event == AuthChangeEvent.tokenRefreshed &&
          authState.session != null) {
        try {
          final profile =
              await repo.verifyOrganizer(authState.session!.user.id);
          state = AsyncData(profile);
        } catch (e, st) {
          state = AsyncError(ErrorMapper.map(e), st);
        }
      }
    });
    ref.onDispose(() => _sub?.cancel());

    final session = repo.currentSession;
    if (session == null) return null;

    try {
      return await repo.verifyOrganizer(session.user.id);
    } on NetworkException {
      rethrow;
    } on UnauthorizedException {
      return null;
    }
  }

  Future<void> enterLocalMode() async {
    await ref.read(localModeProvider.notifier).setLocalMode(true);
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = const AsyncLoading();
    await ref.read(localModeProvider.notifier).setLocalMode(false);
    state = await AsyncValue.guard(() async {
      final repo = ref.read(authRepositoryProvider);
      return repo.signIn(email: email, password: password);
    });
  }

  Future<void> signOut() async {
    final isLocal = ref.read(localModeProvider).value ?? false;
    if (isLocal) {
      await ref.read(localModeProvider.notifier).setLocalMode(false);
    } else {
      final repo = ref.read(authRepositoryProvider);
      await repo.signOut();
    }
    state = const AsyncData(null);
  }
}
