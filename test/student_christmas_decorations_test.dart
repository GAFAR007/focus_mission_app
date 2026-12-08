/**
 * WHAT: Verifies optional December homepage interactions and motion controls.
 * WHY: Seasonal delight must preserve taps, reduced motion and student ownership.
 * HOW: Pump the presentation with deterministic dates and a synthetic bell callback.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/features/student/presentation/student_christmas_decorations.dart';
import 'package:focus_mission_app/features/student/presentation/christmas_world_card.dart';
import 'package:focus_mission_app/shared/widgets/soft_panel.dart';

Future<void> _pump(
  WidgetTester tester, {
  bool reduce = true,
  String theme = 'christmas',
  VoidCallback? ring,
  VoidCallback? tune,
  VoidCallback? mission,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(
          body: StudentChristmasDecorations(
            theme: theme,
            onBellTap: ring,
            onTuneTap: tune,
            builder: (_, ornaments, santa) => SingleChildScrollView(
              child: Column(
                children: [
                  ornaments,
                  ChristmasScatter(
                    seed: 20,
                    child: SoftPanel(
                      child: TextButton(
                        onPressed: mission ?? () {},
                        child: const Text('Open my mission'),
                      ),
                    ),
                  ),
                  const ChristmasScatter(
                    seed: 21,
                    child: SoftPanel(child: Text('My subject report')),
                  ),
                  santa,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets(
    'real card surfaces stay full width with interior snow and clear content',
    (tester) async {
      await _pump(tester);
      final first = tester.getRect(
        find.byKey(const ValueKey('christmas_scatter_20')),
      );
      final second = tester.getRect(
        find.byKey(const ValueKey('christmas_scatter_21')),
      );
      // The existing one-pixel panel border remains around its interior.
      expect(first.left, 1);
      expect(
        first.width,
        tester.view.physicalSize.width / tester.view.devicePixelRatio - 2,
      );
      expect(second.left, first.left);
      expect(second.width, first.width);
      for (final seed in [20, 21]) {
        final surface = tester.getRect(
          find.byKey(ValueKey('christmas_scatter_$seed')),
        );
        final snowFinder = find.byKey(ValueKey('christmas_card_snow_$seed'));
        expect(tester.getRect(snowFinder), surface);
        expect(tester.widget<IgnorePointer>(snowFinder).ignoring, isTrue);
        for (var i = 0; i < 3; i++) {
          final ornament = tester.getRect(
            find.byKey(ValueKey('christmas_${seed}_$i')),
          );
          expect(surface.contains(ornament.topLeft), isTrue);
          expect(
            surface.contains(ornament.bottomRight - const Offset(.01, .01)),
            isTrue,
          );
          final content = tester.getRect(
            find.text(seed == 20 ? 'Open my mission' : 'My subject report'),
          );
          expect(ornament.overlaps(content), isFalse);
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'scattered bells and tunes play only on taps; gifts preserve mission actions',
    (tester) async {
      var rings = 0;
      var tunes = 0;
      var missionTaps = 0;
      await _pump(
        tester,
        ring: () => rings++,
        tune: () => tunes++,
        mission: () => missionTaps++,
      );
      expect(rings, 0);
      expect(tunes, 0);
      await tester.tap(find.byTooltip('Ring Christmas bell'));
      await tester.pump();
      expect(rings, 1);
      await tester.tap(find.byTooltip('Play Christmas tune'));
      await tester.pump();
      expect(tunes, 1);
      final positions = [
        for (var i = 0; i < 3; i++)
          tester.getCenter(find.byKey(ValueKey('christmas_20_$i'))),
      ];
      expect(positions.map((p) => p.dy).toSet().length, 3);
      expect(positions.map((p) => p.dx).toSet().length, 3);
      await tester.tap(find.byTooltip('Make Christmas tree sparkle').first);
      await tester.pumpAndSettle();
      // Reduced motion gives an immediate star response and keeps the tree usable.
      expect(find.byTooltip('Make Christmas tree sparkle'), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('christmas_20_1')),
          matching: find.byIcon(Icons.auto_awesome_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Open Christmas gift').first);
      await tester.pump();
      expect(
        find.text('You bring something special to this world.'),
        findsWidgets,
      );
      await tester.tap(find.text('Open my mission'));
      await tester.pumpAndSettle();
      expect(missionTaps, 1);
      expect(
        find.byType(ChristmasWorldCard),
        findsNWidgets(2),
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('tree bursts then springs back and can react again', (
    tester,
  ) async {
    await _pump(tester, reduce: false);
    final tree = find.byTooltip('Make Christmas tree sparkle').first;
    await tester.tap(tree);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byTooltip('Make Christmas tree sparkle'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(tree);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Pause Christmas decorations'));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
  testWidgets(
    'pause stops moving decorations and system motion preferences win',
    (tester) async {
      await _pump(tester, reduce: false);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.tap(find.byTooltip('Pause Christmas decorations'));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tap(find.byTooltip('Play Christmas decorations'));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await _pump(tester, reduce: true);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reduced motion is on'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Staff off keeps the homepage without seasonal ornaments', (
    tester,
  ) async {
    await _pump(tester, theme: 'off', reduce: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('christmas_ornaments')), findsNothing);
    expect(find.bySemanticsLabel('Santa gently clearing snow'), findsNothing);
    expect(find.text('Open my mission'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
  for (final width in [320.0, 1440.0]) {
    testWidgets('decorations fit width $width with enlarged text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
