/**
 * WHAT: Verifies optional December homepage interactions and motion controls.
 * WHY: Seasonal delight must preserve taps, reduced motion and student ownership.
 * HOW: Pump the presentation with deterministic dates and a synthetic bell callback.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/features/student/presentation/student_christmas_decorations.dart';

Future<void> _pump(
  WidgetTester tester, {
  bool reduce = true,
  int month = 12,
  VoidCallback? ring,
  VoidCallback? mission,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(
          body: StudentChristmasDecorations(
            date: DateTime(2026, month, 7),
            onBellTap: ring,
            builder: (_, ornaments, santa) => SingleChildScrollView(
              child: Column(
                children: [
                  ornaments,
                  TextButton(
                    onPressed: mission ?? () {},
                    child: const Text('Open my mission'),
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
  testWidgets('bells ring only when tapped, trees hide and gifts encourage', (
    tester,
  ) async {
    var rings = 0;
    var missionTaps = 0;
    await _pump(tester, ring: () => rings++, mission: () => missionTaps++);
    expect(rings, 0);
    await tester.tap(find.byTooltip('Ring Christmas bell 1'));
    await tester.pump();
    expect(rings, 1);
    await tester.tap(find.byTooltip('Hide little Christmas tree 1'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide little Christmas tree 1'), findsNothing);
    expect(find.byTooltip('Hide little Christmas tree 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Open Christmas gift 1'));
    await tester.pump();
    expect(
      find.text('You bring something special to this world.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Open my mission'));
    await tester.pumpAndSettle();
    expect(missionTaps, 1);
    expect(find.bySemanticsLabel('Santa gently clearing snow'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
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
  testWidgets('January keeps the homepage without seasonal ornaments', (
    tester,
  ) async {
    await _pump(tester, month: 1, reduce: false);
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
