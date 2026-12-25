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
    SkillLevel skillLevel = SkillLevel.intermediate,
    double? skillRating,
    String? duprId,
  }) async {
    final created = await ref.read(playersRepositoryProvider).createPlayer(
          fullName: fullName,
          nickname: nickname,
          gender: gender,
          skillLevel: skillLevel,
          skillRating: skillRating,
          duprId: duprId,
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
    SkillLevel? skillLevel,
    double? skillRating,
    bool updateSkillRating = false,
    String? duprId,
    bool updateDuprId = false,
  }) async {
    await ref.read(playersRepositoryProvider).updatePlayer(
          playerId: playerId,
          fullName: fullName,
          nickname: nickname,
          gender: gender,
          skillLevel: skillLevel,
          skillRating: skillRating,
          updateSkillRating: updateSkillRating,
          duprId: duprId,
          updateDuprId: updateDuprId,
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
