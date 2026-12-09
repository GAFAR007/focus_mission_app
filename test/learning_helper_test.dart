/**
 * WHAT: Helper navigation, audio preference and dashboard actor continuity tests.
 * WHY: Optional presentation must not start missions, lose context or overwrite
 * a learner's deliberate mute and reduced-motion choices.
 * HOW: Synthetic authenticated pages, failing optional audio and the real modal
 * and Christmas controller; no production student records or voice providers.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/flexible_learning_helper_sheet.dart';
import 'package:focus_mission_app/features/student/presentation/helper_speech_coordinator.dart';
import 'package:focus_mission_app/features/student/presentation/christmas_world_controller.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/models/learning_helper_page.dart';

const session = AuthSession(
  token: 'synthetic',
  user: AppUser(
    id: 'own',
    name: 'Ava Example',
    role: 'student',
    xp: 123,
    streak: 1,
  ),
);

class HelperApi extends FocusMissionApi {
  final calls = <Map<String, dynamic>>[];
  int speeches = 0;
  Completer<LearningHelperPage>? pending;
  @override
  Future<LearningHelperPage> fetchLearningHelper({
    required String token,
    Map<String, dynamic> context = const {},
  }) async {
    expect(token, session.token);
    calls.add(Map.of(context));
    if (context['view'] == 'subject' && pending != null) return pending!.future;
    return page(context);
  }

  LearningHelperPage page(Map<String, dynamic> context) => LearningHelperPage({
    'context': context,
    'theme': 'winter',
    'animationLevel': 'off',
    'voiceApproved': true,
    'title': context['view'] == 'home' ? 'Your learning helper' : 'My subjects',
    'text': context['view'] == 'home'
        ? 'Hello, Ava! Let’s take one small step.'
        : 'Choose your own subject.',
    'breadcrumbs': context['view'] == 'home' ? [] : ['My subjects'],
    'actions': context['view'] == 'home'
        ? [
            {
              'label': 'My subjects',
              'context': {'view': 'subjects'},
            },
          ]
        : [],
    'items': context['view'] == 'subjects'
        ? [
            {
              'label': 'Business',
              'context': {'view': 'subject', 'subjectId': 'business'},
            },
          ]
        : [],
  });
  @override
  Future<Map<String, dynamic>> fetchLearningHelperSpeech({
    required String token,
    required Map<String, dynamic> context,
    String speaker = 'robot',
  }) async {
    speeches++;
    throw Exception('Optional voice unavailable');
  }
}

Future<void> pumpHelper(
  WidgetTester tester,
  HelperApi api,
  double width,
) async {
  tester.view.physicalSize = Size(width, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFlexibleLearningHelperSheet(
              context,
              session: session,
              dashboard: StudentDashboardData.fromJson({
                'student': {'id': 'own', 'name': 'Ava', 'role': 'student'},
              }),
              timetable: const [],
              subjects: const [],
              api: api,
              loadSubjectReport: (_) async => throw Exception('unused'),
            ),
            child: const Text('Open helper'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open helper'));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [390.0, 768.0, 1280.0]) {
    testWidgets(
      'short helper, automatic speech fallback and Back/Home fit $width',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final api = HelperApi();
        await pumpHelper(tester, api, width);
        expect(
          find.text('Hello, Ava! Let’s take one small step.'),
          findsOneWidget,
        );
        expect(api.speeches, 1);
        expect(HelperSpeechCoordinator.active.value, isTrue);
        await tester.ensureVisible(find.text('My subjects'));
        await tester.tap(find.text('My subjects'));
        await tester.pumpAndSettle();
        expect(api.speeches, 2);
        expect(find.text('Business'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(api.calls.last['view'], 'home');
        await tester.tap(find.byTooltip('Close helper'));
        await tester.pumpAndSettle();
        expect(HelperSpeechCoordinator.active.value, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('an idle helper does not poll the backend', (tester) async {
    SharedPreferences.setMockInitialValues({'helper.voice.own': false});
    final api = HelperApi();
    await pumpHelper(tester, api, 390);
    expect(api.calls, hasLength(1));
    await tester.pump(const Duration(minutes: 2));
    expect(api.calls, hasLength(1));
    await tester.tap(find.byTooltip('Close helper'));
    await tester.pumpAndSettle();
  });

  testWidgets('saved mute stays muted; stale navigation cannot replace Home', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'helper.voice.own': false});
    final api = HelperApi();
    await pumpHelper(tester, api, 390);
    expect(api.speeches, 0);
    await tester.ensureVisible(find.text('My subjects'));
    await tester.tap(find.text('My subjects'));
    await tester.pumpAndSettle();
    api.pending = Completer<LearningHelperPage>();
    await tester.ensureVisible(find.text('Business'));
    await tester.tap(find.text('Business'));
    await tester.pump();
    await tester.tap(find.byTooltip('Helper home'));
    await tester.pumpAndSettle();
    api.pending!.complete(api.page({'view': 'subject'}));
    await tester.pumpAndSettle();
    expect(find.text('Hello, Ava! Let’s take one small step.'), findsOneWidget);
    expect(api.speeches, 0);
    await tester.tap(find.byTooltip('Close helper'));
    await tester.pumpAndSettle();
  });
  test(
    'leased actors retain identity, emotion and original carried object',
    () {
      final world = ChristmasWorldController(firstName: 'Ava', seed: 1);
      world.configure(
        level: 'interactive',
        paused: false,
        reducedMotion: false,
      );
      world.register(1, 'Profile', true);
      final elf = world.actors.firstWhere((a) => a.id == 'pip');
      elf.carriedObject = 'original_present';
      elf.emotion = ChristmasEmotion.busy;
      final location = elf.location;
      final guests = world.enterHelper();
      expect(world.inCard(1), isEmpty);
      expect(
        guests.firstWhere((a) => a['id'] == 'pip')['carriedObject'],
        'original_present',
      );
      expect(world.enterHelper(), isEmpty);
      world.leaveHelper();
      expect(elf.location, location);
      expect(elf.carriedObject, 'original_present');
      expect(elf.emotion, ChristmasEmotion.busy);
      expect(
        identical(elf, world.actors.firstWhere((a) => a.id == 'pip')),
        isTrue,
      );
      world.dispose();
    },
  );
}
