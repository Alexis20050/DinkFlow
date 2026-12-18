import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/features/players/data/players_repository.dart';
import 'package:sheeshaball/features/players/domain/player.dart';

final playersProvider =
    AsyncNotifierProvider<PlayersController, List<Player>>(
  PlayersController.new,
);

class PlayersController extends AsyncNotifier<List<Player>> {
  @override
  Future<List<Player>> build() async {
    return ref.watch(playersRepositoryProvider).fetchPlayers();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(playersRepositoryProvider).fetchPlayers(),
    );
  }

  Future<Player> addPlayer({
    required String fullName,
    String? nickname,
    PlayerGender gender = PlayerGender.male,
  }) async {
    final created = await ref.read(playersRepositoryProvider).createPlayer(
          fullName: fullName,
          nickname: nickname,
          gender: gender,
        );
    await refresh();
    return created;
  }

  Future<int> addPlayersBatch(
    List<({String fullName, String? nickname, PlayerGender gender})> entries,
  ) async {
    final count =
        await ref.read(playersRepositoryProvider).createPlayersBatch(entries);
    await refresh();
    return count;
  }

  Future<void> updatePlayer({
    required String playerId,
    required String fullName,
    String? nickname,
    required PlayerGender gender,
  }) async {
    await ref.read(playersRepositoryProvider).updatePlayer(
          playerId: playerId,
          fullName: fullName,
          nickname: nickname,
          gender: gender,
        );
    await refresh();
  }

  Future<void> setArchived(String playerId, {required bool archived}) async {
    await ref
        .read(playersRepositoryProvider)
        .setArchived(playerId, archived: archived);
    await refresh();
  }
}
