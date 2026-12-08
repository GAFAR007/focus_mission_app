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
  AudioPlayer? _voice;
  StreamSubscription<Duration>? _position;
  StreamSubscription<void>? _complete;
  void Function()? _voiceDone;
  bool _playing = false;
  bool get supportsVoice => true;
  bool get voicePlaying => _playing;
  Future<bool> playVoice(
    String asset, {
    required void Function(double) onPosition,
    required void Function() onDone,
  }) async {
    stopVoice();
    if (!RegExp(r'^sounds/christmas/voices/[a-z0-9_]+\.mp3$').hasMatch(asset)) {
      return false;
    }
    final player = _voice ??= AudioPlayer();
    _voiceDone = onDone;
    _playing = true;
    _position = player.onPositionChanged.listen(
      (p) => onPosition(p.inMilliseconds / 1000),
    );
    _complete = player.onPlayerComplete.listen((_) => stopVoice());
    try {
      await player.setVolume(.55);
      await player.play(AssetSource(asset));
      return true;
    } catch (_) {
      stopVoice();
      return false;
    }
  }

  void stopVoice() {
    _playing = false;
    _position?.cancel();
    _complete?.cancel();
    final done = _voiceDone;
    _voiceDone = null;
    if (_voice != null) unawaited(_voice!.stop());
    done?.call();
  }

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
    stopVoice();
    final player = _player;
    if (player != null) unawaited(player.stop());
  }

  void dispose() {
    stopVoice();
    if (_voice != null) unawaited(_voice!.dispose());
    final player = _player;
    if (player != null) unawaited(player.dispose());
  }
}
