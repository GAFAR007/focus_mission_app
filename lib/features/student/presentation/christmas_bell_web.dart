/**
 * WHAT: Plays tap-triggered Christmas bells and a short festive tune on web.
 * WHY: A direct browser play call preserves the student's click gesture.
 * HOW: Resolve Flutter's bundled asset URLs, play directly from the gesture,
 * stop previous sounds and report playback failure without blocking learning.
 */
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use, dangling_library_doc_comments, slash_for_doc_comments
import 'dart:html' as html;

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

  bool get supportsVoice => html.window.speechSynthesis != null;
  void speak(String text) {
    if (!supportsVoice) return;
    try {
      final synth = html.window.speechSynthesis;
      synth?.cancel();
      synth?.speak(html.SpeechSynthesisUtterance(text)..lang = 'en-GB'..rate = .9..pitch = .9..volume = .45);
    } catch (_) { /* WHY: Speech bubbles remain the accessible primary feedback. */ }
  }
  void stopVoice() => html.window.speechSynthesis?.cancel();

  void stop() {
    stopVoice();
    _audio.pause();
    _tune.pause();
  }

  void dispose() => stop();
}
