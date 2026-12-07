/**
 * WHAT: Plays the optional Christmas bell on native Flutter targets.
 * WHY: The homepage uses the existing audio dependency without web-only imports.
 * HOW: Lazily play one low-volume asset after a tap and dispose the player.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';

class ChristmasBell {
  AudioPlayer? _player;
  Future<void> ring() async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setVolume(0.35);
      await player.stop();
      await player.play(AssetSource('sounds/christmas/bell.wav'));
    } catch (_) {
      // WHY: Optional sound cannot block learning if audio is unavailable.
    }
  }

  void dispose() {
    final player = _player;
    if (player != null) unawaited(player.dispose());
  }
}
