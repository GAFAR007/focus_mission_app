/**
 * WHAT: Plays the student homepage's short Christmas bell on web.
 * WHY: A direct browser play call preserves the student's click gesture.
 * HOW: Reuse one quiet audio element; never autoplay and stop on disposal.
 */
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use, dangling_library_doc_comments, slash_for_doc_comments
import 'dart:html' as html;

class ChristmasBell {
  final _audio = html.AudioElement('assets/sounds/christmas/bell.wav')
    ..preload = 'auto'
    ..volume = 0.35;

  Future<void> ring() async {
    try {
      _audio.currentTime = 0;
      await _audio.play();
    } catch (_) {
      // WHY: A blocked media policy must never interrupt the student homepage.
    }
  }

  void dispose() => _audio.pause();
}
