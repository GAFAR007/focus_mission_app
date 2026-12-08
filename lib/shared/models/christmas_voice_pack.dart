/**
 * WHAT: Versioned, bundled free character recordings and mouth timing.
 * WHY: Student interactions need no paid service, microphone, personal data or
 * browser TTS; captions remain available if an audio asset cannot play.
 * HOW: Load only the reviewed asset manifest and address clips by stable IDs.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:convert';
import 'package:flutter/services.dart';

class ChristmasVoiceLine {
  ChristmasVoiceLine(Map<String, dynamic> json)
    : id = json['id'] as String,
      actor = json['actor'] as String,
      name = json['name'] as String,
      emotion = json['emotion'] as String,
      text = json['text'] as String,
      voice = json['voice'] as String,
      asset = json['asset'] as String,
      duration = (json['duration'] as num).toDouble(),
      envelope = (json['envelope'] as List)
          .cast<num>()
          .map((n) => n.toDouble())
          .toList();
  final String id, actor, name, emotion, text, voice, asset;
  final double duration;
  final List<double> envelope;
  double mouthAt(double seconds) {
    final index = (seconds * 10).floor();
    return index >= 0 && index < envelope.length ? envelope[index] : 0;
  }
}

class ChristmasVoicePack {
  ChristmasVoicePack(Map<String, dynamic> json)
    : lines = {
        for (final entry in json['lines'] as List)
          (entry as Map<String, dynamic>)['id'] as String: ChristmasVoiceLine(
            entry,
          ),
      };
  final Map<String, ChristmasVoiceLine> lines;
  static const version = 'kokoro-free-v1';
  static Future<ChristmasVoicePack> load() async => ChristmasVoicePack(
    jsonDecode(
          await rootBundle.loadString(
            'assets/sounds/christmas/voices/manifest.json',
          ),
        )
        as Map<String, dynamic>,
  );
}
