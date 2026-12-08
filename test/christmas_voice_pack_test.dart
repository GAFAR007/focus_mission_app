/**
 * WHAT: Verifies the actual bundled free voices and caption/mouth metadata.
 * WHY: A successful generation request is insufficient; missing audio, shared
 * identities or broken timing would silently restore an unusable experience.
 * HOW: Read every shipped clip, enforce the fixed registry and test silence.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/shared/models/christmas_voice_pack.dart';
import 'package:focus_mission_app/features/student/presentation/christmas_world_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'four stable free identities have real cached recordings and bounded mouth timing',
    () async {
      final pack = await ChristmasVoicePack.load();
      expect(pack.lines.length, 41);
      final voices = <String, String>{};
      for (final line in pack.lines.values) {
        final file = File('assets/${line.asset}');
        expect(await file.length(), greaterThan(5000));
        expect(line.duration, inInclusiveRange(2, 15));
        expect(line.envelope.length, closeTo(line.duration * 10, 2));
        expect(line.mouthAt(line.duration + 1), 0);
        expect(line.mouthAt(-1), 0);
        voices[line.actor] = line.voice;
        expect(pack.lines.containsKey('${line.actor}_happy'), isTrue);
        expect(pack.lines.containsKey('${line.actor}_busy'), isTrue);
        expect(line.text, isNot(contains('[laugh')));
      }
      expect(voices.values.toSet().length, 4);
      expect(voices.keys, containsAll(['santa', 'snowdrop', 'pip', 'fern']));
    },
  );
  test(
    'speech is serialised, direct taps cancel pending turns and silence closes every mouth',
    () {
      final world = ChristmasWorldController();
      addTearDown(world.dispose);
      world.configure(
        level: 'interactive',
        paused: false,
        reducedMotion: false,
      );
      world.register(1, 'Profile', true);
      world.register(2, 'Business', true);
      world.actors[1].x = .54;
      world.actors[2].x = .70;
      expect(world.beginDelivery('pip'), isTrue);
      expect(world.speeches.length, 2);
      expect(world.speeches.last.start, greaterThan(world.speeches.first.end));
      world.interact('santa');
      expect(world.speeches.length, 1);
      expect(world.speeches.single.actor.id, 'santa');
      world.setSpeaking('santa', true, .8);
      expect(world.speakingActor, 'santa');
      world.setSpeaking('pip', true, .5);
      expect(world.actors.first.mouth, 0);
      world.setSpeaking('pip', false);
      expect(world.actors.every((a) => a.mouth == 0 && !a.speaking), isTrue);
    },
  );
}
