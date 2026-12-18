import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ScoreDraftService {
  const ScoreDraftService._();

  static String _key(String matchId) => 'score_draft_$matchId';

  static Future<void> saveDraft({
    required String matchId,
    required List<({int scoreA, int scoreB})> games,
    required String idempotencyKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'idempotency_key': idempotencyKey,
      'games': games
          .map((g) => {'a': g.scoreA, 'b': g.scoreB})
          .toList(),
    });
    await prefs.setString(_key(matchId), payload);
  }

  static Future<({String idempotencyKey, List<({int scoreA, int scoreB})> games})?>
      loadDraft(String matchId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(matchId));
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final key = map['idempotency_key'] as String;
      final list = (map['games'] as List<dynamic>)
          .map((e) => (
                scoreA: (e['a'] as num).toInt(),
                scoreB: (e['b'] as num).toInt(),
              ))
          .toList();
      return (idempotencyKey: key, games: list);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearDraft(String matchId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(matchId));
  }
}
