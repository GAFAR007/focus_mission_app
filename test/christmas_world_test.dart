/**
 * WHAT: Tests the coordinated Christmas presentation and real bundled artwork.
 * WHY: Friendly character continuity must preserve learning input, staff limits,
 * accessibility, authenticated personalisation and honest achievement feedback.
 * HOW: Advance a deterministic scene clock and render the same card surface used
 * by the dashboard with generated production atlases and synthetic profiles.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/features/student/presentation/christmas_world_controller.dart';
import 'package:focus_mission_app/features/student/presentation/christmas_world_card.dart';

void advance(ChristmasWorldController world, double seconds) {
  for (var i = 0; i < (seconds * 10).ceil(); i++) {
    world.advance(.1);
  }
}

ChristmasWorldController engine() {
  final world = ChristmasWorldController(firstName: 'Alex Example', seed: 1);
  world.configure(level: 'interactive', paused: false, reducedMotion: false);
  world.register(4, 'Student profile', true);
  world.register(5, 'Daily XP', true);
  return world;
}

void main() {
  test(
    'single greeting uses only the supplied profile first name; double tap is busy once',
    () {
      final world = engine();
      addTearDown(world.dispose);
      expect(world.interact('santa'), contains('Alex'));
      expect(world.actors.first.interactions, 1);
      expect(world.frame(world.actors.first), anyOf(2, 3));
      final second = engine();
      addTearDown(second.dispose);
      expect(second.interact('santa', doubleTap: true), contains('clearing'));
      expect(second.actors.first.interactions, 2);
      expect(second.frame(second.actors.first), 4);
      expect(second.interact('santa'), isNot(contains('Example')));
    },
  );
  test(
    'repeated greetings change actual face frames, walk away and recover gently',
    () {
      final world = engine();
      addTearDown(world.dispose);
      final santa = world.actors.first;
      final frames = <int>[];
      for (var i = 0; i < 6; i++) {
        world.interact('santa');
        frames.add(world.frame(santa));
      }
      expect(frames.toSet(), containsAll([4, 5, 8, 9]));
      expect(santa.leavingForSpace, isTrue);
      advance(world, 4);
      expect(santa.walking, isTrue);
      advance(world, 65);
      expect(santa.interactions, 0);
      expect(santa.emotion, isNot(ChristmasEmotion.grumpy));
    },
  );
  test(
    'card edge travel preserves actor identity and its red present until arrival',
    () {
      final world = engine();
      addTearDown(world.dispose);
      final elf = world.actors[1];
      elf.location = 4;
      elf.destination = 5;
      elf.x = 1.13;
      elf.behaviour = ChristmasBehaviour.walking;
      world.advance(.12);
      world.advance(.12);
      expect(elf.location, 5);
      expect(elf.x, lessThan(0));
      expect(identical(elf, world.actors[1]), isTrue);
      expect(elf.carriedObject, 'red-gold');
      expect(world.frame(elf), anyOf(10, 11));
      advance(world, 9);
      expect(elf.location, 5);
      expect(elf.carriedObject, isNull);
    },
  );
  test(
    'all eleven activities are scheduled with varied props over a continuing world',
    () {
      final world = engine();
      addTearDown(world.dispose);
      final activities = <ChristmasActivity>{};
      for (var i = 0; i < 14000; i++) {
        world.advance(.1);
        activities.add(world.actors.first.activity);
      }
      expect(activities, containsAll(ChristmasActivity.values));
    },
  );
  test(
    'staff levels bound the cast; pause and reduced motion freeze activity',
    () {
      final world = engine();
      addTearDown(world.dispose);
      world.configure(level: 'calm', paused: false, reducedMotion: false);
      expect(world.activeActors.length, 2);
      world.configure(level: 'interactive', paused: true, reducedMotion: false);
      final clock = world.time;
      advance(world, 50);
      expect(world.time, clock);
      world.configure(level: 'interactive', paused: false, reducedMotion: true);
      advance(world, 50);
      expect(world.time, clock);
      world.configure(level: 'off', paused: false, reducedMotion: false);
      expect(world.activeActors, isEmpty);
    },
  );
  test('off-screen actors do not run or accumulate skipped animation work', () {
    final world = engine();
    addTearDown(world.dispose);
    final santa = world.actors.first;
    world.register(4, 'Student profile', false);
    final phase = santa.phase;
    advance(world, 30);
    expect(santa.phase, phase);
  });
  test(
    'achievement praise requires an increase after the real snapshot baseline',
    () {
      final world = engine();
      addTearDown(world.dispose);
      world.observeProgress(xp: 100, completed: 3);
      expect(world.actors.first.speech, isNull);
      world.observeProgress(xp: 100, completed: 3);
      expect(world.actors.first.speech, isNull);
      world.observeProgress(xp: 110, completed: 3);
      expect(world.actors.first.speech, contains('XP has grown'));
      world.observeProgress(xp: 110, completed: 4);
      expect(world.actors.first.speech, contains('mission completed'));
    },
  );
  testWidgets(
    'production character atlas renders a grounded ledge and resolves pointer taps',
    (tester) async {
      final atlas = await tester.runAsync(ChristmasWorldAtlas.load);
      expect(atlas, isNotNull);
      final world = engine();
      var speech = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              height: 160,
              child: ChristmasWorldCard(
                world: world,
                seed: 4,
                label: 'Student profile',
                atlas: atlas!,
                onSpeech: (text) => speech = text,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final santa = find.byKey(const ValueKey('christmas_actor_santa'));
      expect(santa, findsOneWidget);
      final rect = tester.getRect(santa);
      expect(rect.bottom, closeTo(149, 3));
      await tester.tap(santa);
      await tester.pump(const Duration(milliseconds: 350));
      expect(speech, contains('Alex'));
      expect(world.actors.first.interactions, 1);
      await tester.tap(santa);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(santa);
      await tester.pump(const Duration(milliseconds: 350));
      expect(world.actors.first.interactions, 2);
      expect(speech, contains('clearing'));
      Focus.of(tester.element(santa)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(world.actors.first.interactions, 3);
      await tester.pump(const Duration(seconds: 7));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      atlas.dispose();
    },
  );
  testWidgets(
    'phone and enlarged text keep speech inside the dedicated scenery strip',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final atlas = await tester.runAsync(ChristmasWorldAtlas.load);
      final world = engine();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.4),
                disableAnimations: true,
              ),
              child: SizedBox(
                height: 160,
                child: ChristmasWorldCard(
                  world: world,
                  seed: 4,
                  label: 'Card',
                  atlas: atlas!,
                  onSpeech: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      world.interact('santa');
      await tester.pump();
      expect(tester.takeException(), isNull);
      final message = find.textContaining('Ho, ho, ho! Hello, Alex!');
      expect(message, findsOneWidget);
      expect(tester.getRect(message).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(message).right, lessThanOrEqualTo(320));
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      atlas.dispose();
    },
  );
}
