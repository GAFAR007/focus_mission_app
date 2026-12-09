/**
 * WHAT: Verifies the compact student dashboard and permanent session cards.
 * WHY: Layout changes must preserve reports, mission selection, helper actions,
 * XP values and distinct certification states at every screen size.
 * HOW: Pump the real dashboard with synthetic API fixtures and exercise its
 * existing entry points without performing production account operations.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/student_dashboard_screen.dart';
import 'package:focus_mission_app/features/student/presentation/student_subject_report_screen.dart';
import 'package:focus_mission_app/features/student/presentation/student_result_report_screen.dart';
import 'package:focus_mission_app/features/student/presentation/flexible_learning_helper_sheet.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/models/learning_helper_page.dart';
import 'package:focus_mission_app/shared/widgets/profile_avatar_button.dart';
import 'package:focus_mission_app/shared/widgets/focus_scaffold.dart';
import 'package:focus_mission_app/shared/widgets/progress_hero_card.dart';
import 'package:focus_mission_app/shared/widgets/soft_panel.dart';

const _session = AuthSession(
  token: 'synthetic-token',
  user: AppUser(
    id: 'student',
    name: 'Student Example',
    role: 'student',
    xp: 554,
    streak: 1,
  ),
);

class _StudentApi extends FocusMissionApi {
  final bool scheduled;
  int dashboardXp = 554;
  int dashboardLoads = 0;
  int timetableLoads = 0;
  bool hasMissions = false;
  List<Map<String, dynamic>> assignments = [];
  String? requestedMission;
  bool hasResult = false;
  bool hasPapers = false;
  String? requestedSession;
  String? requestedSubject;
  String? requestedResult;
  _StudentApi({this.scheduled = false});

  @override
  Future<LearningHelperPage> fetchLearningHelper({
    required String token,
    Map<String, dynamic> context = const {},
  }) async => LearningHelperPage({
    'title': 'Your learning helper',
    'text': 'Hello, Student! Choose one small step.',
    'context': context,
    'theme': 'off',
    'animationLevel': 'off',
    'voiceApproved': false,
    'actions': [
      {
        'label': 'My subjects',
        'context': {'view': 'subjects'},
      },
    ],
  });

  TodaySchedule get schedule => TodaySchedule.fromJson({
    'day': 'Monday',
    'room': 'Room 2',
    'morningMission': {'id': 'art', 'name': 'Art'},
    'afternoonMission': {'id': 'english', 'name': 'English'},
  });

  @override
  Future<StudentDashboardData> fetchStudentDashboard({
    required String token,
    required String studentId,
  }) async {
    dashboardLoads++;
    expect(token, _session.token);
    expect(studentId, _session.user.id);
    return StudentDashboardData.fromJson({
      'student': {
        'id': 'student',
        'name': 'Student Example',
        'role': 'student',
        'xp': dashboardXp,
        'streak': 1,
        'daysSinceFirstLogin': 200,
      },
      if (scheduled)
        'today': {
          'day': schedule.day,
          'room': schedule.room,
          'morningMission': {'id': 'art', 'name': 'Art'},
          'afternoonMission': {'id': 'english', 'name': 'English'},
        },
      'dailyXp': {
        'dateKey': '2026-09-27',
        'totalXp': 20,
        'totalXpCap': 200,
        'dailyLoginXp': 20,
      },
      'assignedMissions': assignments,
      'recentSessions': [
        {
          'subjectName': 'Art',
          'focusScore': 80,
          'sessionType': 'morning',
          'completedQuestions': 5,
        },
        {
          'subjectName': 'Sport',
          'focusScore': 100,
          'sessionType': 'afternoon',
          'completedQuestions': 10,
        },
      ],
      'subjectProgress': [
        for (final name in ['Art', 'English', 'Sport'])
          {
            'subjectId': name.toLowerCase(),
            'subjectName': name,
            'completionPercentage': 25,
            'averageScore': 75,
          },
      ],
      if (hasPapers)
        'todayStandalonePapers': [
          {
            'id': 'test',
            'paperKind': 'TEST',
            'title': 'Assigned test',
            'status': 'published',
            'durationMinutes': 20,
            'sessionType': 'morning',
          },
          {
            'id': 'exam',
            'paperKind': 'EXAM',
            'title': 'Completed exam',
            'status': 'published',
            'latestSession': {
              'status': 'submitted',
              'resultPackageId': 'paper-result',
            },
          },
        ],
      'subjectCertification': [
        {
          'subjectId': 'art',
          'subjectName': 'Art',
          'certificationEnabled': true,
          'requiredTaskCodes': ['P1', 'P2'],
          'passedTaskCodes': ['P1'],
          'remainingTaskCodes': ['P2'],
        },
        {
          'subjectId': 'sport',
          'subjectName': 'Sport',
          'certificationEnabled': true,
          'certificateUnlocked': true,
          'requiredTaskCodes': ['P1'],
          'passedTaskCodes': ['P1'],
        },
      ],
    });
  }

  @override
  Future<List<TodaySchedule>> fetchStudentTimetable({
    required String token,
    required String studentId,
  }) async {
    timetableLoads++;
    return scheduled ? [schedule] : [];
  }

  @override
  Future<List<MissionPayload>> fetchStudentAssignedMissions({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
  }) async {
    expect(token, _session.token);
    expect(studentId, 'student');
    requestedSubject = subjectId;
    requestedSession = sessionType;
    return hasMissions
        ? [
            MissionPayload.fromJson({
              'id': 'mission',
              'title': 'Assigned art mission',
              'subject': {'id': 'art', 'name': 'Art'},
              'draftFormat': 'QUESTIONS',
              'sessionType': sessionType,
              'status': 'published',
              'availableOnDate': '2026-09-27',
              'questionCount': 5,
            }),
          ]
        : [];
  }

  @override
  Future<StartedMission> startSession({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    String? missionId,
  }) {
    requestedMission = missionId;
    return Completer<StartedMission>().future;
  }

  @override
  Future<StudentSubjectReportData> fetchStudentSubjectReport({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    requestedSubject = subjectId;
    return StudentSubjectReportData.fromJson({
      'subject': {'id': subjectId, 'name': subjectId},
      'certification': {},
      'missionHistory': hasResult
          ? [
              {'resultPackageId': 'saved-result'},
            ]
          : [],
    });
  }

  @override
  Future<ResultPackageData> fetchStudentResultReport({
    required String token,
    required String resultPackageId,
  }) {
    requestedResult = resultPackageId;
    return Completer<ResultPackageData>().future;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  double width = 1440,
  _StudentApi? api,
}) async {
  // WHY: Dashboard route tests use the same stable canvas as reduced-motion users.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  SharedPreferences.setMockInitialValues({
    'shown_student_dashboard_welcome_keys_v1': ['student:2026-09-27'],
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: StudentDashboardScreen(
        session: _session,
        api: api ?? _StudentApi(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'teacher switch opens a compact login and cancellation retains student',
    (tester) async {
      final api = _StudentApi();
      await _pump(tester, width: 390, api: api);
      final initialLoads = api.dashboardLoads;
      await tester.tap(find.text('Switch to teacher'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('teacher_switch_email')), findsOneWidget);
      expect(find.byKey(const Key('teacher_switch_password')), findsOneWidget);
      expect(find.text('School access code'), findsNothing);
      await tester.tap(find.byTooltip('Close teacher sign-in'));
      await tester.pumpAndSettle();
      expect(find.byType(StudentDashboardScreen), findsOneWidget);
      expect(api.dashboardLoads, initialLoads);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'focusMission.authToken',
        ),
        _session.token,
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 1440.0]) {
    testWidgets('student appearance changes only the canvas at $width', (
      tester,
    ) async {
      final api = _StudentApi();
      await _pump(tester, width: width, api: api);
      final scaffold = find.byType(FocusScaffold);
      BoxDecoration canvas() =>
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: scaffold,
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      final lightCanvas = canvas();
      final panels = tester
          .widgetList<SoftPanel>(find.byType(SoftPanel))
          .map((panel) => [panel.colors, panel.padding, panel.solid])
          .toList();
      final hero = tester.widget<ProgressHeroCard>(
        find.byType(ProgressHeroCard),
      );
      final nameStyle = tester.widget<Text>(find.text('Student Example')).style;
      final headingStyle = tester
          .widget<Text>(find.text("Today's lessons"))
          .style;
      final headerSize = tester.getSize(find.byType(AppearanceToggleButton));
      expect(headerSize.width, greaterThanOrEqualTo(44));
      expect(headerSize.height, greaterThanOrEqualTo(44));

      await tester.tap(find.byTooltip('Switch to dark mode'));
      await tester.pumpAndSettle();
      expect(canvas().gradient!.colors, const [
        Color(0xFF18283D),
        Color(0xFF22384F),
      ]);
      expect(find.byTooltip('Switch to light mode'), findsOneWidget);
      expect(
        tester
            .widget<ProgressHeroCard>(find.byType(ProgressHeroCard))
            .currentXp,
        hero.currentXp,
      );
      expect(
        tester.widget<Text>(find.text('Student Example')).style,
        nameStyle,
      );
      expect(
        tester.widget<Text>(find.text("Today's lessons")).style,
        headingStyle,
      );
      expect(
        tester
            .widgetList<SoftPanel>(find.byType(SoftPanel))
            .map((panel) => [panel.colors, panel.padding, panel.solid])
            .toList(),
        panels,
      );
      expect(Theme.of(tester.element(scaffold)).brightness, Brightness.light);
      expect(find.text('554 / 6,000 XP'), findsOneWidget);
      expect(find.text('20 / 200 XP'), findsOneWidget);
      expect(api.dashboardLoads, 1);
      expect(api.timetableLoads, 1);
      expect(api.requestedMission, isNull);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Switch to light mode'));
      await tester.pumpAndSettle();
      expect(canvas(), lightCanvas);
      expect(api.dashboardLoads, 1);
      expect(api.timetableLoads, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('permanent sessions and subject actions fit width $width', (
      tester,
    ) async {
      await _pump(tester, width: width);
      expect(tester.takeException(), isNull);
      expect(find.text('Morning session'), findsOneWidget);
      expect(find.text('Afternoon session'), findsOneWidget);
      expect(find.text('No mission assigned yet'), findsNWidgets(2));
      expect(find.text('Start Mission'), findsNothing);
      expect(find.text('View subject report'), findsNWidgets(3));
      expect(find.text('Open latest result'), findsNWidgets(3));
      expect(find.text('Helper'), findsOneWidget);
      // WHY: Compare actual painted panels, not a surrounding decoration wrapper.
      Offset cardPosition(String label) => tester.getTopLeft(
        find
            .ancestor(
              of: find.text(label).first,
              matching: find.byType(SoftPanel),
            )
            .first,
      );
      final morning = cardPosition('Morning session');
      final afternoon = cardPosition('Afternoon session');
      if (width >= 768) {
        expect(afternoon.dy, morning.dy);
        expect(afternoon.dx, greaterThan(morning.dx));
      } else {
        expect(afternoon.dx, morning.dx);
        expect(afternoon.dy, greaterThan(morning.dy));
      }
      final first = cardPosition('Art');
      final second = cardPosition('English');
      if (width >= 768) {
        expect(second.dy, first.dy);
        expect(second.dx, greaterThan(first.dx));
      } else {
        expect(second.dy, greaterThan(first.dy));
      }
    });
  }

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('persistent assignments and task-focus panel at $width', (
      tester,
    ) async {
      final api = _StudentApi()
        ..assignments = [
          for (final state in ['available', 'completed', 'redo_requested'])
            {
              'id': state,
              'title': 'Business $state',
              'subject': {'id': 'business', 'name': 'Business'},
              'taskCodes': ['P3'],
              'sessionType': 'afternoon',
              'availableOnDate': '2026-09-21',
              'availableOnDay': 'Monday',
              'assignmentStatus': state,
              'assignmentAttempt': state == 'redo_requested' ? 2 : 1,
              if (state == 'completed')
                'latestResultPackageId': 'previous-result',
              if (state == 'redo_requested') 'redoOfMissionId': 'completed',
            },
        ];
      await _pump(tester, width: width, api: api);
      expect(find.text('Morning session'), findsOneWidget);
      expect(find.text('Afternoon session'), findsOneWidget);
      expect(find.text('Business completed'), findsNothing);
      expect(find.text('Business available'), findsNothing);
      expect(find.text('Business redo_requested'), findsNothing);
      expect(find.text('Business 2'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(ActionChip, 'P3 2'));
      await tester.tap(find.widgetWithText(ActionChip, 'P3 2'));
      await tester.pumpAndSettle();
      expect(find.text('Business · P3'), findsWidgets);
      expect(find.text('Completed · Locked · Attempt 1'), findsOneWidget);
      expect(find.text('View result'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('View result'));
      await tester.tap(find.text('View result'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(api.requestedResult, 'previous-result');
      expect(api.requestedMission, isNull);
    });
  }

  testWidgets(
    'available assignment starts its existing mission ID on a weekend',
    (tester) async {
      final api = _StudentApi()
        ..assignments = [
          {
            'id': 'old-monday-mission',
            'title': 'Business P3',
            'taskCodes': ['P3'],
            'subject': {'id': 'business', 'name': 'Business'},
            'sessionType': 'afternoon',
            'assignmentStatus': 'available',
            'availableOnDate': '2026-09-21',
          },
        ];
      await _pump(tester, api: api);
      await tester.ensureVisible(
        find.byKey(const ValueKey('available_subject_business')),
      );
      await tester.tap(
        find.byKey(const ValueKey('available_subject_business')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start mission'));
      await tester.tap(find.text('Start mission'));
      await tester.pump();
      expect(api.requestedMission, 'old-monday-mission');
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets(
      '11 outstanding missions stay in a compact subject index at $width',
      (tester) async {
        final api = _StudentApi()
          ..assignments = [
            for (var i = 0; i < 11; i++)
              {
                'id': 'assignment-$i',
                'title': 'Outstanding mission $i',
                'subject': {
                  'id': i < 2 ? 'maths' : 'life',
                  'name': i < 2 ? 'Mathematics' : 'Life Skill',
                },
                'taskCodes': ['P2'],
                'sessionType': 'afternoon',
                'availableOnDate': '2026-09-21',
                'availableOnDay': 'Monday',
                'assignmentStatus': i == 0
                    ? 'in_progress'
                    : i == 1
                    ? 'redo_requested'
                    : 'available',
                if (i == 1) 'redoOfMissionId': 'previous-attempt',
                'assignmentAttempt': i == 1 ? 2 : 1,
              },
          ];
        await _pump(tester, api: api, width: width);
        expect(find.text('Mathematics 2'), findsOneWidget);
        expect(find.text('Life Skill 9'), findsOneWidget);
        expect(
          find.text('1 in progress · Choose a subject to continue.'),
          findsOneWidget,
        );
        for (var i = 0; i < 11; i++) {
          expect(find.text('Outstanding mission $i'), findsNothing);
        }
        expect(find.text('Start mission'), findsNothing);
        expect(find.text('Continue'), findsNothing);
        expect(find.text('View all missions'), findsOneWidget);
        expect(
          find.byTooltip('P2 · In progress · 2 available · 2 total'),
          findsOneWidget,
        );
        // Opening the summary is navigation only. Starting still requires an
        // explicit action on the same assignment ID in the shared panel.
        await tester.ensureVisible(
          find.byKey(const ValueKey('available_subject_maths')),
        );
        await tester.tap(find.byKey(const ValueKey('available_subject_maths')));
        await tester.pumpAndSettle();
        expect(api.requestedMission, isNull);
        expect(find.text('Outstanding mission 0'), findsOneWidget);
        expect(find.text('Outstanding mission 1'), findsOneWidget);
        expect(find.text('Outstanding mission 2'), findsNothing);
        expect(find.text('In progress · Attempt 1'), findsOneWidget);
        expect(find.text('Redo requested · Attempt 2'), findsOneWidget);
        expect(
          find.text('Assigned 2026-09-21 · Original lesson: Monday afternoon'),
          findsNWidgets(2),
        );
        expect(find.text('Continue'), findsOneWidget);
        expect(find.text('Start again'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(api.requestedMission, 'assignment-0');
      },
    );
  }

  testWidgets(
    'View all exposes every available record once and preserves redo action',
    (tester) async {
      final api = _StudentApi()
        ..assignments = [
          for (var i = 0; i < 3; i++)
            {
              'id': 'redo-$i',
              'title': 'Redo mission $i',
              'taskCodes': ['P2', 'M1'],
              'subject': {'id': 'maths', 'name': 'Mathematics'},
              'sessionType': 'morning',
              'assignmentStatus': 'redo_requested',
              'redoOfMissionId': 'old-$i',
              'assignmentAttempt': 2,
            },
        ];
      await _pump(tester, api: api);
      await tester.ensureVisible(find.text('View all missions'));
      await tester.tap(find.text('View all missions'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(find.text('Redo mission $i'), findsOneWidget);
      }
      expect(find.text('3 available missions'), findsOneWidget);
      expect(api.requestedMission, isNull);
      await tester.tap(find.text('Start again').first);
      await tester.pumpAndSettle();
      expect(api.requestedMission, 'redo-0');
    },
  );

  testWidgets('profile journey uses the current dashboard balance', (
    tester,
  ) async {
    final api = _StudentApi()..dashboardXp = 6420;
    await _pump(tester, api: api);
    final profile = tester.widget<ProfileAvatarButton>(
      find.byType(ProfileAvatarButton),
    );
    profile.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Total XP: 6,420'), findsNWidgets(2));
    expect(find.text('6K Journey Complete'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('XP, focus and certification states retain their data', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('554 / 6,000 XP'), findsOneWidget);
    expect(find.text('20 / 200 XP'), findsOneWidget);
    expect(find.text('Daily bonus 20/20'), findsOneWidget);
    expect(find.text('Performance 0/100'), findsOneWidget);
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('Still needed: P2'), findsOneWidget);
    expect(find.text('Not active'), findsOneWidget);
    expect(find.text('Certificate unlocked'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scheduled sessions retain actions when assignments are empty', (
    tester,
  ) async {
    final api = _StudentApi(scheduled: true);
    await _pump(tester, api: api);
    expect(find.text('Start Mission'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Start Mission').last);
    await tester.tap(find.text('Start Mission').last);
    await tester.pumpAndSettle();
    expect(api.requestedSubject, 'english');
    expect(api.requestedSession, 'afternoon');
    expect(
      find.text(
        'No unfinished missions for this lesson today. Check Available Missions for earlier work.',
      ),
      findsOneWidget,
    );
    expect(find.text('Morning session'), findsOneWidget);
    expect(find.text('Afternoon session'), findsOneWidget);
  });

  testWidgets('mission action opens existing assigned mission picker', (
    tester,
  ) async {
    final api = _StudentApi(scheduled: true)..hasMissions = true;
    await _pump(tester, api: api);
    await tester.ensureVisible(find.text('Start Mission').first);
    await tester.tap(find.text('Start Mission').first);
    await tester.pumpAndSettle();
    expect(api.requestedSubject, 'art');
    expect(api.requestedSession, 'morning');
    expect(find.byType(StudentMissionPickerSheet), findsOneWidget);
    expect(find.text('Assigned art mission'), findsOneWidget);
  });

  testWidgets('both subject buttons retain report and latest-result routes', (
    tester,
  ) async {
    final api = _StudentApi()..hasResult = true;
    await _pump(tester, api: api);
    await tester.ensureVisible(find.text('View subject report').first);
    await tester.tap(find.text('View subject report').first);
    await tester.pumpAndSettle();
    expect(find.byType(StudentSubjectReportScreen), findsOneWidget);
    expect(api.requestedSubject, 'art');
    Navigator.of(tester.element(find.byType(StudentSubjectReportScreen))).pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open latest result').first);
    await tester.tap(find.text('Open latest result').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(StudentResultReportScreen), findsOneWidget);
    expect(api.requestedResult, 'saved-result');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Helper keeps its existing sheet on mobile', (tester) async {
    await _pump(tester, width: 390);
    await tester.tap(find.text('Helper'));
    await tester.pumpAndSettle();
    expect(find.byType(FlexibleLearningHelperSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('paper and assessment result actions remain available', (
    tester,
  ) async {
    final api = _StudentApi()..hasPapers = true;
    await _pump(tester, api: api);
    expect(find.text('Start Test'), findsOneWidget);
    expect(find.text('View result'), findsOneWidget);
    await tester.ensureVisible(find.text('View result'));
    await tester.tap(find.text('View result'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(api.requestedResult, 'paper-result');
    expect(find.byType(StudentResultReportScreen), findsOneWidget);
  });

  testWidgets('latest result keeps its empty-history feedback', (tester) async {
    await _pump(tester);
    await tester.ensureVisible(find.text('Open latest result').first);
    await tester.tap(find.text('Open latest result').first);
    await tester.pumpAndSettle();
    expect(
      find.text('No completed results are saved for Art yet.'),
      findsOneWidget,
    );
  });
}
