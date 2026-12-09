/**
 * WHAT: Verifies month filtering, staff theme saves and student presentation.
 * WHY: Optional decoration must remain staff controlled, resilient and readable.
 * HOW: Use synthetic preferences and delayed replies without production data.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/models/student_seasonal_theme.dart';
import 'package:focus_mission_app/shared/widgets/student_seasonal_theme_panel.dart';
import 'package:focus_mission_app/shared/widgets/soft_panel.dart';
import 'package:focus_mission_app/features/student/presentation/student_christmas_decorations.dart';

class _Api extends FocusMissionApi {
  final themes = <String, String>{'a': 'off', 'b': 'kindness'};
  final levels = <String, String>{};
  final voices = <String, String>{};
  final writes = <String>[];
  bool fail = false;
  Completer<String>? pending;
  @override
  Future<StudentSeasonalPreference> fetchStudentSeasonalPreference({
    required String token,
    required String studentId,
  }) async {
    if (fail) throw Exception('synthetic unavailable');
    return StudentSeasonalPreference(
      theme: themes[studentId] ?? 'off',
      animationLevel: levels[studentId] ?? 'calm',
      voicePack: voices[studentId] ?? 'off',
    );
  }

  @override
  Future<StudentSeasonalPreference> saveStudentSeasonalPreference({
    required String token,
    required String studentId,
    required String theme,
    required String animationLevel,
    String? voicePack,
  }) async {
    writes.add('$studentId:$theme');
    if (fail) throw Exception('synthetic unavailable');
    if (pending != null) {
      return StudentSeasonalPreference(
        theme: await pending!.future,
        animationLevel: animationLevel,
      );
    }
    if (voicePack != null) voices[studentId] = voicePack;
    themes[studentId] = theme;
    levels[studentId] = animationLevel;
    return StudentSeasonalPreference(
      theme: theme,
      voicePack: voices[studentId] ?? 'off',
      animationLevel: animationLevel,
    );
  }
}

Future<void> _panel(
  WidgetTester tester,
  _Api api, {
  String id = 'a',
  bool manager = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StudentSeasonalThemePanel(
            token: 'synthetic',
            allowVoiceStudio: manager,
            studentId: id,
            api: api,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _allMonths(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('seasonal_month_filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('All months').last);
  await tester.pumpAndSettle();
}

Future<void> _chooseWinter(WidgetTester tester) async {
  await _allMonths(tester);
  await tester.tap(
    find.byWidgetPredicate(
      (w) =>
          w is DropdownButtonFormField<String> &&
          w.key.toString().contains('seasonal_theme_choice'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Winter sparkle · January').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'management auditions before explicit voice approval; teacher controls omit Voice Studio',
    (tester) async {
      final api = _Api();
      await _panel(tester, api);
      await tester.tap(find.text('Student appearance · Seasonal themes'));
      await tester.pumpAndSettle();
      expect(find.text('Voice Studio · Free recordings'), findsNothing);
      await _panel(tester, api, manager: true);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Voice Studio · Free recordings'));
      await tester.tap(find.text('Voice Studio · Free recordings'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      final approval = find.widgetWithText(
        SwitchListTile,
        'Approve free voices for this student',
      );
      await tester.ensureVisible(approval);
      for (
        var i = 0;
        i < 20 && tester.widget<SwitchListTile>(approval).onChanged == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(tester.widget<SwitchListTile>(approval).onChanged, isNotNull);
      await tester.tap(approval);
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      final apply = find.byKey(const Key('apply_student_theme'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(api.voices['a'], 'kokoro-free-v1');
      expect(api.writes, ['a:off']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('staff apply an animation-only change explicitly', (
    tester,
  ) async {
    final api = _Api();
    await _panel(tester, api);
    await tester.tap(find.text('Student appearance · Seasonal themes'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.key.toString().contains('seasonal_animation_'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Interactive · Christmas world').last);
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(find.byKey(const Key('apply_student_theme')));
    await tester.pumpAndSettle();
    expect(api.levels['a'], 'interactive');
    expect(api.themes['a'], 'off');
  });
  testWidgets(
    'student can reduce but cannot exceed the staff animation limit',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: StudentChristmasDecorations(
                theme: 'christmas',
                animationLevel: 'calm',
                builder: (_, header, footer) =>
                    Column(children: [header, footer]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Christmas world settings'));
      await tester.pumpAndSettle();
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.items!.map((i) => i.value), ['off', 'calm']);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('all twelve month filters have a finished neutral fallback', () {
    for (var month = 1; month <= 12; month++) {
      final themes = StudentSeasonalTheme.forMonth(month).map((t) => t.id);
      expect(themes, contains('calm'));
      if (month == 1) expect(themes, contains('winter'));
      if (month == 2) expect(themes, contains('kindness'));
      if ([3, 4].contains(month)) expect(themes, contains('easter'));
      if (month == 12) expect(themes, contains('christmas'));
    }
    expect(StudentSeasonalTheme.forMonth(null).length, 5);
    expect(StudentSeasonalTheme.forMonth(5).map((t) => t.id), ['calm']);
  });
  testWidgets(
    'month filtering never saves; staff explicitly apply and disable',
    (tester) async {
      final api = _Api();
      await _panel(tester, api);
      await tester.tap(find.text('Student appearance · Seasonal themes'));
      await tester.pumpAndSettle();
      await _chooseWinter(tester);
      expect(api.writes, isEmpty);
      expect(find.text('Active: Off'), findsOneWidget);
      await tester.tap(find.byKey(const Key('apply_student_theme')));
      await tester.pumpAndSettle();
      expect(api.writes, ['a:winter']);
      expect(find.text('Active: Winter sparkle'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              w.key.toString().contains('seasonal_theme_choice'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off · No decorations').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_student_theme')));
      await tester.pumpAndSettle();
      expect(api.themes['a'], 'off');
    },
  );
  testWidgets(
    'save failures keep confirmed state; stale student replies are ignored',
    (tester) async {
      final api = _Api();
      await _panel(tester, api);
      await tester.tap(find.text('Student appearance · Seasonal themes'));
      await tester.pumpAndSettle();
      await _chooseWinter(tester);
      api.fail = true;
      await tester.tap(find.byKey(const Key('apply_student_theme')));
      await tester.pumpAndSettle();
      expect(find.text('Active: Off'), findsOneWidget);
      expect(
        find.text('Theme was not saved. Please try again.'),
        findsOneWidget,
      );
      api.fail = false;
      api.pending = Completer<String>();
      await tester.tap(find.byKey(const Key('apply_student_theme')));
      await tester.pump();
      await _panel(tester, api, id: 'b');
      api.pending!.complete('winter');
      await tester.pumpAndSettle();
      expect(find.text('Active: Kindness & friendship'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('staff controls fit a small phone with enlarged text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1000);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _panel(tester, _Api());
    await tester.tap(find.text('Student appearance · Seasonal themes'));
    await tester.pumpAndSettle();
    await _chooseWinter(tester);
    expect(tester.takeException(), isNull);
  });
  for (final theme in StudentSeasonalTheme.available) {
    testWidgets(
      '${theme.id} stays inside the card and reacts without auto-playing sound',
      (tester) async {
        var sounds = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: StudentChristmasDecorations(
                  theme: theme.id,
                  onBellTap: () => sounds++,
                  onTuneTap: () => sounds++,
                  builder: (_, header, footer) => SingleChildScrollView(
                    child: Column(
                      children: [
                        header,
                        const ChristmasScatter(
                          seed: 21,
                          child: SoftPanel(child: Text('My mission')),
                        ),
                        footer,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(theme.name), findsOneWidget);
        expect(
          find.byKey(const ValueKey('christmas_card_snow_21')),
          findsOneWidget,
        );
        expect(sounds, 0);
        await tester.tap(
          find.byKey(
            ValueKey(
              theme.id == 'christmas'
                  ? 'world_object_tree_21'
                  : 'christmas_21_1',
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (theme.id != 'christmas') {
          expect(find.byIcon(Icons.auto_awesome_rounded), findsWidgets);
        }
        expect(sounds, 0);
        expect(find.text('My mission'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'approved defaults enable voices and effects while preserving a personal mute across refresh',
    (tester) async {
      final api = _Api()
        ..themes['a'] = 'christmas'
        ..levels['a'] = 'interactive'
        ..voices['a'] = 'kokoro-free-v1';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: StudentChristmasDecorations(
                api: api,
                session: const AuthSession(
                  token: 'synthetic',
                  user: AppUser(id: 'a', name: 'Learner', role: 'student'),
                ),
                builder: (_, header, footer) =>
                    Column(children: [header, footer]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Christmas world settings'));
      await tester.pumpAndSettle();
      final voices = find.widgetWithText(SwitchListTile, 'Character voices');
      final effects = find.widgetWithText(SwitchListTile, 'Sound effects');
      expect(tester.widget<SwitchListTile>(voices).value, isTrue);
      expect(tester.widget<SwitchListTile>(effects).value, isTrue);
      expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        'interactive',
      );
      // WHY: Actual bundled assets load asynchronously; test the usable control,
      // not merely its displayed value while the optional pack is loading.
      for (
        var i = 0;
        i < 40 && tester.widget<SwitchListTile>(voices).onChanged == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(tester.widget<SwitchListTile>(voices).onChanged, isNotNull);
      await tester.ensureVisible(voices);
      await tester.tap(voices);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(voices).value, isFalse);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(voices).value, isFalse);
      expect(api.writes, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'unapproved voices remain off despite the enabled playback default',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: StudentChristmasDecorations(
                theme: 'christmas',
                animationLevel: 'interactive',
                builder: (_, header, footer) =>
                    Column(children: [header, footer]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Christmas world settings'));
      await tester.pumpAndSettle();
      final voices = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Character voices'),
      );
      expect(voices.value, isFalse);
      expect(voices.onChanged, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'an open student screen follows staff activation and off changes',
    (tester) async {
      final api = _Api();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: StudentChristmasDecorations(
                api: api,
                session: const AuthSession(
                  token: 'synthetic',
                  user: AppUser(id: 'a', name: 'Learner', role: 'student'),
                ),
                builder: (_, header, footer) => Column(
                  children: [header, const Text('Open mission'), footer],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Winter sparkle'), findsNothing);
      api.themes['a'] = 'winter';
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('Winter sparkle'), findsOneWidget);
      api.themes['a'] = 'off';
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('Winter sparkle'), findsNothing);
      expect(find.text('Open mission'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
