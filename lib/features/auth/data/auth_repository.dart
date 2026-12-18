import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/errors/app_exception.dart';
import 'package:sheeshaball/core/services/supabase_service.dart';
import 'package:sheeshaball/features/auth/domain/organizer_profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(supabaseClientProvider));
});

class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient? _client;

  Session? get currentSession => _client?.auth.currentSession;

  Stream<AuthState> get onAuthStateChange =>
      _client?.auth.onAuthStateChange ?? const Stream.empty();

  Future<OrganizerProfile> signIn({
    required String email,
    required String password,
  }) async {
    final client = _client;
    if (client == null) {
      throw const UnauthorizedException(
        'Cloud configuration is missing. Use Offline (Local Mode) instead.',
      );
    }
    try {
      final response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw const UnauthorizedException('Sign-in failed. No user returned.');
      }
      return await verifyOrganizer(user.id);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<OrganizerProfile> verifyOrganizer(String userId) async {
    final client = _client;
    if (client == null) {
      throw const UnauthorizedException('Cloud configuration is missing.');
    }
    try {
      final row = await client
          .from('organizer_profiles')
          .select()
          .eq('user_id', userId)
          .eq('is_active', true)
          .maybeSingle();

      if (row == null) {
        await client.auth.signOut();
        throw const UnauthorizedException(
          'This account is not registered as an active organizer.',
        );
      }
      return OrganizerProfile.fromJson(row);
    } catch (e) {
      if (e is AppException) rethrow;
      throw ErrorMapper.map(e);
    }
  }

  Future<void> signOut() async {
    await _client?.auth.signOut();
  }
}
