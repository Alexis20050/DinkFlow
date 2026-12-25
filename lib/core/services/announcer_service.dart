import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';

enum AnnouncerMode {
  voiceOn('Voice ON'),
  muted('Muted');

  const AnnouncerMode(this.label);
  final String label;
}

class CourtCalloutEvent {
  const CourtCalloutEvent({
    required this.courtName,
    required this.message,
    required this.timestamp,
  });

  final String courtName;
  final String message;
  final DateTime timestamp;
}

/// Pluggable speech backend so tests can verify spoken output without platform channels.
abstract class SpeechOutput {
  Future<void> speak(String text);
  Future<void> stop();
}

class FlutterTtsSpeechOutput implements SpeechOutput {
  FlutterTts? _tts;
  bool _configured = false;

  Future<FlutterTts> _ensureTts() async {
    final tts = _tts ??= FlutterTts();
    if (!_configured) {
      _configured = true;
      try {
        await tts.setLanguage('en-US');
        await tts.setSpeechRate(0.48);
        await tts.setVolume(1.0);
        await tts.setPitch(1.0);
        await tts.awaitSpeakCompletion(false);
      } catch (_) {
        // Ignore platform setup errors in headless environments
      }
    }
    return tts;
  }

  @override
  Future<void> speak(String text) async {
    try {
      final tts = await _ensureTts();
      await tts.stop();
      await tts.speak(text);
    } catch (_) {
      // Ignore platform channel errors in headless tests
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

final speechOutputProvider = Provider<SpeechOutput>((ref) {
  return FlutterTtsSpeechOutput();
});

final announcerModeProvider =
    NotifierProvider<AnnouncerModeNotifier, AnnouncerMode>(
  AnnouncerModeNotifier.new,
);

class AnnouncerModeNotifier extends Notifier<AnnouncerMode> {
  @override
  AnnouncerMode build() => AnnouncerMode.voiceOn;

  void setMode(AnnouncerMode mode) => state = mode;

  AnnouncerMode toggle() {
    state = state == AnnouncerMode.voiceOn
        ? AnnouncerMode.muted
        : AnnouncerMode.voiceOn;
    return state;
  }
}

final latestCalloutProvider =
    NotifierProvider<LatestCalloutNotifier, CourtCalloutEvent?>(
  LatestCalloutNotifier.new,
);

class LatestCalloutNotifier extends Notifier<CourtCalloutEvent?> {
  @override
  CourtCalloutEvent? build() => null;

  void emit(CourtCalloutEvent event) => state = event;
  void clear() => state = null;
}

final announcerServiceProvider = Provider<AnnouncerService>((ref) {
  return AnnouncerService(ref);
});

/// Handles real spoken TTS callouts, tactile haptics, and live TV spotlight events.
class AnnouncerService {
  AnnouncerService(this._ref);

  final Ref _ref;

  String buildCalloutText({
    required String courtName,
    required String teamALabel,
    required String teamBLabel,
    List<SessionPlayer> onDeck = const [],
  }) {
    final base = '$courtName: $teamALabel versus $teamBLabel.';
    if (onDeck.isEmpty) return base;
    final names = onDeck.map((p) => p.player.shortName).join(', ');
    return '$base On deck: $names.';
  }

  Future<void> announceToggle(AnnouncerMode nextMode) async {
    final speech = _ref.read(speechOutputProvider);
    if (nextMode == AnnouncerMode.muted) {
      await speech.stop();
      return;
    }
    try {
      await HapticFeedback.selectionClick();
    } catch (_) {}
    await speech.speak('Voice callouts enabled.');
  }

  Future<void> announceCourtCall({
    required String courtName,
    required String teamALabel,
    required String teamBLabel,
    List<SessionPlayer> onDeck = const [],
  }) async {
    final mode = _ref.read(announcerModeProvider);
    final message = buildCalloutText(
      courtName: courtName,
      teamALabel: teamALabel,
      teamBLabel: teamBLabel,
      onDeck: onDeck,
    );

    _ref.read(latestCalloutProvider.notifier).emit(
          CourtCalloutEvent(
            courtName: courtName,
            message: message,
            timestamp: DateTime.now().toUtc(),
          ),
        );

    if (mode == AnnouncerMode.muted) return;

    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
    await _ref.read(speechOutputProvider).speak(message);
  }
}
