/**
 * WHAT: Plays optional Christmas bells and a festive tune on native targets.
 * WHY: The homepage uses the existing audio dependency without web-only imports.
 * HOW: Lazily play one low-volume asset after a tap and dispose the player.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';

class ChristmasBell {
  AudioPlayer? _player;
  // WHY: Native targets retain visible speech without introducing a new TTS SDK.
  bool get supportsVoice => false;
  void speak(String text) {}
  void stopVoice() {}
  Future<bool> ring({bool melody = false}) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setVolume(melody ? 0.45 : 0.55);
      await player.stop();
      await player.play(
        AssetSource('sounds/christmas/${melody ? 'tune' : 'bell'}.wav'),
      );
      return true;
    } catch (_) {
      // WHY: Optional sound cannot block learning if audio is unavailable.
      return false;
    }
  }

  void stop() {
    final player = _player;
    if (player != null) unawaited(player.stop());
  }

  void dispose() {
    final player = _player;
    if (player != null) unawaited(player.dispose());
  }
}
