/**
 * WHAT: Plays tap-triggered Christmas bells and a short festive tune on web.
 * WHY: A direct browser play call preserves the student's click gesture.
 * HOW: Resolve Flutter's bundled asset URLs, play directly from the gesture,
 * stop previous sounds and report playback failure without blocking learning.
 */
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use, dangling_library_doc_comments, slash_for_doc_comments
import 'dart:html' as html;
import 'dart:async';

class ChristmasBell {
  // WHY: Flutter web adds its own assets/ prefix to the declared asset key.
  // The old URL missed that prefix and returned the app HTML instead of audio.
  final _audio = html.AudioElement('assets/assets/sounds/christmas/bell.wav')
    ..preload = 'auto'
    ..volume = 0.55;
  final _tune = html.AudioElement('assets/assets/sounds/christmas/tune.wav')
    ..preload = 'auto'
    ..volume = 0.45;

  Future<bool> ring({bool melody = false}) async {
    try {
      stop();
      final audio = melody ? _tune : _audio;
      // WHY: Seeking before metadata is available can reject the first tap.
      if (audio.readyState > 0) audio.currentTime = 0;
      await audio.play();
      return true;
    } catch (_) {
      // WHY: Show optional sound feedback while preserving every learning action.
      return false;
    }
  }

  html.AudioElement? _voice;
  StreamSubscription<html.Event>? _ended, _error;
  Timer? _mouth;
  void Function()? _voiceDone;
  bool get supportsVoice => true;
  bool get voicePlaying => _voice != null;

  Future<bool> playVoice(
    String asset, {
    required void Function(double) onPosition,
    required void Function() onDone,
  }) async {
    stopVoice();
    // WHY: Only bundled approved clips can be played. No network generation,
    // arbitrary URL, browser narrator or student information leaves the app.
    if (!RegExp(r'^sounds/christmas/voices/[a-z0-9_]+\.mp3$').hasMatch(asset)) {
      return false;
    }
    final audio = html.AudioElement('assets/assets/$asset')..volume = .55;
    _voice = audio;
    _voiceDone = onDone;
    _ended = audio.onEnded.listen((_) => stopVoice());
    _error = audio.onError.listen((_) => stopVoice());
    try {
      await audio.play();
      if (_voice != audio) return false;
      _mouth = Timer.periodic(const Duration(milliseconds: 80), (_) {
        if (!audio.paused) onPosition(audio.currentTime.toDouble());
      });
      return true;
    } catch (_) {
      if (_voice == audio) stopVoice();
      return false;
    }
  }

  void stopVoice() {
    final done = _voiceDone;
    _voiceDone = null;
    _mouth?.cancel();
    _ended?.cancel();
    _error?.cancel();
    final audio = _voice;
    _voice = null;
    audio?.pause();
    audio?.removeAttribute('src');
    done?.call();
  }

  void stop() {
    stopVoice();
    _audio.pause();
    _tune.pause();
  }

  void dispose() => stop();
}
