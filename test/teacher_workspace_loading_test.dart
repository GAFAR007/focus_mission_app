/**
 * WHAT:
 * Verifies the teacher workspace two-stage loading and parallel API batches.
 * WHY:
 * Teachers need the selected learner and timetable quickly, while delayed
 * secondary responses must never overwrite a newly selected learner.
 * The all-student certification view must preserve status colours and handle
 * independent loading failures without changing the selected learner.
 * The ZIP period follows school-configured half-terms and academic years,
 * independently of latest work updates and whole-certification totals.
 * HOW:
 * Use delayed HTTP fixtures to prove dependency waves, then pump the real
 * teacher screen with controllable supplemental responses.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/teacher/presentation/teacher_session_screen.dart';
import 'package:focus_mission_app/features/teacher/presentation/standalone_paper_screen.dart';
import 'package:focus_mission_app/features/teacher/models/standalone_paper_models.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/widgets/notification_panel.dart';
import 'package:focus_mission_app/shared/widgets/avatar_badge.dart';
import 'package:focus_mission_app/shared/widgets/focus_scaffold.dart';
import 'package:focus_mission_app/shared/widgets/soft_panel.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _session = AuthSession(
  token: 'synthetic-token',
  user: AppUser(
    id: 'teacher-1',
    name: 'Synthetic Teacher',
    role: 'teacher',
    subjectSpecialty: 'Business',
  ),
);

const _students = <StudentSummary>[
  StudentSummary(
    id: 'student-a',
    name: 'Student Alpha',
    avatar: 'https://example.invalid/student-alpha.png',
    xp: 10,
    streak: 1,
    yearGroup: 'Year 10',
  ),
  StudentSummary(
    id: 'student-b',
    name: 'Student Beta',
    xp: 20,
    streak: 2,
    yearGroup: 'Year 11',
  ),
];

const _subjects = <SubjectSummary>[
  SubjectSummary(id: 'business', name: 'Business'),
];

StudentDashboardData _dashboardFor(
  StudentSummary student, {
  List<Map<String, dynamic>> certifications = const [],
}) {
  return StudentDashboardData.fromJson(<String, dynamic>{
    'student': <String, dynamic>{
      'id': student.id,
      'name': student.name,
      'role': 'student',
      'xp': student.xp,
      'streak': student.streak,
      'yearGroup': student.yearGroup,
    },
    'recentSessions': const <dynamic>[],
    'dailyXp': const <String, dynamic>{},
    'subjectProgress': const <dynamic>[],
    'subjectCertification': certifications,
    'todayStandalonePapers': const <dynamic>[],
  });
}

TeacherWorkspaceData _essentialWorkspace(
  String requestedStudentId, {
  List<Map<String, dynamic>> certifications = const [],
  bool scheduled = false,
}) {
  final selected = _students.firstWhere(
    (student) => student.id == requestedStudentId,
    orElse: () => _students.first,
  );
  return TeacherWorkspaceData(
    session: _session,
    students: _students,
    teacherSubjects: _subjects,
    selectedStudent: selected,
    selectedDashboard: _dashboardFor(selected, certifications: certifications),
    timetable: scheduled
        ? [
            for (final day in [
              'Monday',
              'Tuesday',
              'Wednesday',
              'Thursday',
              'Friday',
              'Saturday',
              'Sunday',
            ])
              TodaySchedule(
                day: day,
                room: 'Room 1',
                morningMission: _subjects.first,
                afternoonMission: _subjects.first,
                morningTeacher: const TeacherSummary(
                  id: 'teacher-1',
                  name: 'Synthetic Teacher',
                ),
                afternoonTeacher: const TeacherSummary(
                  id: 'teacher-1',
                  name: 'Synthetic Teacher',
                ),
              ),
          ]
        : const <TodaySchedule>[],
    criteria: const <CriterionOverview>[],
    draftMissions: const <MissionPayload>[],
    recentMissions: const <MissionPayload>[],
    studentResults: const <ResultHistoryItem>[],
    notificationInbox: const NotificationInboxData(
      unreadCount: 0,
      notifications: <AppNotification>[],
    ),
    targets: const <TargetSummary>[],
  );
}

TeacherWorkspaceSupplementalData _supplementalFor(
  String studentId,
  String message,
) {
  return TeacherWorkspaceSupplementalData(
    criteria: const <CriterionOverview>[],
    draftMissions: const <MissionPayload>[],
    recentMissions: const <MissionPayload>[],
    studentResults: const <ResultHistoryItem>[],
    notificationInbox: NotificationInboxData(
      unreadCount: 1,
      notifications: <AppNotification>[
        AppNotification(
          id: 'notification-$studentId',
          type: 'criterion_submitted',
          title: message,
          message: message,
          isRead: false,
          studentId: studentId,
        ),
      ],
    ),
    targets: const <TargetSummary>[],
  );
}

MissionPayload _draftMission({
  required String id,
  required String title,
  required String taskCode,
  String draftFormat = 'QUESTIONS',
}) {
  return MissionPayload.fromJson(<String, dynamic>{
    'id': id,
    'title': title,
    'draftFormat': draftFormat,
    'questionCount': 5,
    'taskCodes': <String>[taskCode],
    'status': 'draft',
    'subject': const <String, dynamic>{'id': 'business', 'name': 'Business'},
    'availableOnDate': '2026-09-25',
  });
}

TeacherWorkspaceSupplementalData _supplementalWithDraftMissions() {
  return TeacherWorkspaceSupplementalData(
    criteria: const <CriterionOverview>[],
    draftMissions: <MissionPayload>[
      _draftMission(id: 'draft-p1', title: 'P1 Draft', taskCode: 'P1'),
      _draftMission(id: 'draft-p2', title: 'P2 Draft', taskCode: 'P2'),
      _draftMission(
        id: 'draft-m1',
        title: 'M1 Draft',
        taskCode: 'M1',
        draftFormat: 'THEORY',
      ),
    ],
    recentMissions: const <MissionPayload>[],
    studentResults: const <ResultHistoryItem>[],
    notificationInbox: const NotificationInboxData(
      unreadCount: 0,
      notifications: <AppNotification>[],
    ),
    targets: const <TargetSummary>[],
  );
}

Map<String, dynamic> _responseForPath(String path) {
  if (path.endsWith('/teacher/students')) {
    return <String, dynamic>{
      'students': _students
          .map(
            (student) => <String, dynamic>{
              'id': student.id,
              'name': student.name,
              'avatar': student.avatar,
              'xp': student.xp,
              'streak': student.streak,
              'yearGroup': student.yearGroup,
            },
          )
          .toList(growable: false),
    };
  }
  if (path.endsWith('/teacher/subjects')) {
    return <String, dynamic>{
      'subjects': const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'business', 'name': 'Business'},
      ],
    };
  }
  if (path.contains('/student/dashboard/')) {
    final student = path.endsWith('student-b') ? _students[1] : _students[0];
    return <String, dynamic>{
      'student': <String, dynamic>{
        'id': student.id,
        'name': student.name,
        'role': 'student',
      },
      'recentSessions': const <dynamic>[],
      'dailyXp': const <String, dynamic>{},
      'subjectProgress': const <dynamic>[],
      'subjectCertification': const <dynamic>[],
      'todayStandalonePapers': const <dynamic>[],
    };
  }
  if (path.contains('/student/timetable/')) {
    return <String, dynamic>{'timetable': const <dynamic>[]};
  }
  if (path.contains('/criterion/student/')) {
    return <String, dynamic>{
      'student': const <String, dynamic>{
        'id': 'student-b',
        'name': 'Student Beta',
      },
      'criteria': const <dynamic>[],
    };
  }
  if (path.endsWith('/notifications')) {
    return <String, dynamic>{
      'unreadCount': 0,
      'notifications': const <dynamic>[],
    };
  }
  if (path.contains('/teacher/missions/drafts/') ||
      path.contains('/teacher/missions/recent/')) {
    return <String, dynamic>{'missions': const <dynamic>[]};
  }
  if (path.contains('/teacher/students/') && path.endsWith('/results')) {
    return <String, dynamic>{'results': const <dynamic>[]};
  }
  if (path.contains('/mentor/overview/')) {
    return <String, dynamic>{
      'student': const <String, dynamic>{
        'id': 'student-b',
        'name': 'Student Beta',
      },
      'metrics': const <String, dynamic>{},
      'targets': const <dynamic>[],
      'recentSessions': const <dynamic>[],
    };
  }
  throw StateError('Unexpected request path: $path');
}

class _ControlledTeacherWorkspaceApi extends FocusMissionApi {
  _ControlledTeacherWorkspaceApi({
    this.certifications = const [],
    this.scheduled = false,
  });

  final bool scheduled;
  int workspaceLoads = 0;

  final List<Map<String, dynamic>> certifications;

  final Map<String, Completer<TeacherWorkspaceSupplementalData>>
  supplementalByStudent =
      <String, Completer<TeacherWorkspaceSupplementalData>>{};

  @override
  Future<TeacherWorkspaceData> loadTeacherWorkspace({
    required AuthSession session,
    String? selectedStudentId,
    String dateKey = '',
    bool includeSupplementalData = true,
  }) async {
    workspaceLoads++;
    return _essentialWorkspace(
      (selectedStudentId ?? '').trim(),
      certifications: certifications,
      scheduled: scheduled,
    );
  }

  @override
  Future<List<SubjectCertificationSummary>> fetchTeacherStudentCertification({
    required String token,
    required String studentId,
  }) async => [];

  @override
  Future<List<StandalonePaperDraft>> fetchReusableStandalonePapers({
    required String token,
    required String studentId,
  }) async => [];

  @override
  Future<List<StandalonePaperDraft>> fetchStandalonePapers({
    required String token,
    required String studentId,
    required String paperKind,
  }) async => [];

  @override
  Future<TeacherWorkspaceSupplementalData> loadTeacherWorkspaceSupplemental({
    required AuthSession session,
    required String studentId,
    String dateKey = '',
  }) {
    return supplementalByStudent
        .putIfAbsent(studentId, Completer<TeacherWorkspaceSupplementalData>.new)
        .future;
  }
}

class _CertificationOverviewApi extends _ControlledTeacherWorkspaceApi {
  final Map<String, Completer<List<SubjectCertificationSummary>>> requests = {};
  final List<String> requestedStudents = [];
  final Map<String, Completer<List<int>>> exports = {};
  final List<String> exportedStudents = [];
  final Map<String, Completer<List<int>>> archives = {};
  final List<String> archivedStudents = [];
  final Map<String, Completer<List<int>>> teacherCopies = {};
  final List<String> teacherCopyStudents = [];

  @override
  Future<List<int>> exportStudentTeacherPdf({
    required String token,
    required String studentId,
  }) {
    expect(token, _session.token);
    teacherCopyStudents.add(studentId);
    return teacherCopies
        .putIfAbsent(studentId, Completer<List<int>>.new)
        .future;
  }

  int calendarRevision = 3;
  bool noCalendar = false;
  bool calendarFailure = false;

  List<SchoolReportingCalendar> get calendars => noCalendar
      ? []
      : [
          for (final year in [2026, 2025])
            SchoolReportingCalendar(
              academicYear: '$year-${year + 1}',
              revision: calendarRevision,
              halfTerms: [
                SchoolHalfTerm(
                  name: 'Autumn 1',
                  startDate: '$year-09-01',
                  endDate: '$year-10-23',
                ),
                SchoolHalfTerm(
                  name: 'Autumn 2',
                  startDate: '$year-11-02',
                  endDate: '$year-12-18',
                ),
                SchoolHalfTerm(
                  name: 'Spring 1',
                  startDate: '${year + 1}-01-04',
                  endDate: '${year + 1}-02-12',
                ),
                SchoolHalfTerm(
                  name: 'Spring 2',
                  startDate: '${year + 1}-02-22',
                  endDate: '${year + 1}-03-26',
                ),
                SchoolHalfTerm(
                  name: 'Summer 1',
                  startDate: '${year + 1}-04-12',
                  endDate: '${year + 1}-05-28',
                ),
                SchoolHalfTerm(
                  name: 'Summer 2',
                  startDate: '${year + 1}-06-07',
                  endDate: '${year + 1}-07-23',
                ),
              ],
            ),
        ];

  @override
  Future<List<SchoolReportingCalendar>> fetchTeacherReportingCalendars({
    required String token,
  }) async {
    expect(token, _session.token);
    if (calendarFailure) throw Exception('Synthetic calendar unavailable');
    return calendars;
  }

  bool multipleUnits = false;
  Completer<MarkedWorkExportOptions>? delayedArchiveOptions;
  final List<String> archiveScopes = [];

  @override
  Future<MarkedWorkExportOptions> fetchMarkedWorkExportOptions({
    required String token,
    required String studentId,
  }) async => delayedArchiveOptions != null
      ? delayedArchiveOptions!.future
      : MarkedWorkExportOptions(
          units: [
            if (multipleUnits)
              const MarkedWorkExportUnit(
                id: 'unit-12',
                title: 'Another unit',
                unitNumber: 12,
              ),
            const MarkedWorkExportUnit(
              id: 'unit-11',
              title: 'Business Online',
              unitNumber: 11,
            ),
          ],
          calendars: calendars,
        );

  @override
  Future<TaskFocusArchiveDownload> exportMarkedStudentWorkArchive({
    required String token,
    required String studentId,
    required String unitId,
    required String academicYear,
    required String halfTerm,
    required int calendarRevision,
  }) async {
    expect(token, _session.token);
    expect(unitId, 'unit-11');
    expect(calendarRevision, this.calendarRevision);
    archiveScopes.add('$academicYear/$halfTerm');
    archivedStudents.add(studentId);
    final bytes = await archives
        .putIfAbsent(studentId, Completer<List<int>>.new)
        .future;
    return TaskFocusArchiveDownload(
      bytes: bytes,
      fileName:
          'Student - Unit 11 - Business Online - $halfTerm - 2026-12-05.zip',
    );
  }

  @override
  Future<List<int>> exportStudentPowerpoint({
    required String token,
    required String studentId,
  }) {
    expect(token, _session.token);
    exportedStudents.add(studentId);
    return exports.putIfAbsent(studentId, Completer<List<int>>.new).future;
  }

  @override
  Future<List<SubjectCertificationSummary>> fetchTeacherStudentCertification({
    required String token,
    required String studentId,
  }) {
    expect(token, _session.token);
    requestedStudents.add(studentId);
    return requests
        .putIfAbsent(
          studentId,
          Completer<List<SubjectCertificationSummary>>.new,
        )
        .future;
  }
}

SubjectCertificationSummary _overviewCertification({
  String? updatedAt,
  String? updatedOn,
}) {
  return SubjectCertificationSummary.fromJson({
    'subjectId': 'business',
    'subjectName': 'Business',
    'latestWorkUpdatedAt': updatedAt,
    'latestWorkUpdatedOn': updatedOn,
    'certificationLabel': 'Course Certification',
    'requiredTaskCodes': ['D1', 'M4', 'P10', 'P3', 'P2', 'P1'],
    'passedTaskCodes': ['P1'],
    'completionPercentage': 17,
    'evidenceRows': [
      {
        'taskCode': 'P1',
        'status': 'passed',
        'bestScorePercent': 86,
        'completedAt': '2026-12-01T10:00:00Z',
        'reason': 'Theory and Assessment A passed.',
      },
      {'taskCode': 'P2', 'status': 'pending_review'},
      {'taskCode': 'P3', 'status': 'not_passed'},
    ],
  });
}

Future<void> _pumpTeacherScreen(
  WidgetTester tester,
  FocusMissionApi api,
) async {
  await tester.binding.setSurfaceSize(const Size(1440, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: TeacherSessionScreen(session: _session, api: api),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

// WHAT: Reach lazily built roster controls through the real scroll surface.
// WHY: Filters scroll on phones and exports can stay busy behind their dialog.
Future<void> _revealRosterControl(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final scroll = find.descendant(
      of: find.byKey(const Key('student_certification_scroll')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pump();
  }
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.descendant(
        of: find.byKey(const Key('student_certification_scroll')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ),
      maxScrolls: 40,
    );
  }
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // WHY: Workspace tests exercise loading and actions, not continuous festive
    // animation. Use the real reduced-motion path so settling stays meaningful.
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  tearDown(
    () => TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
        .clearAccessibilityFeaturesTestValue(),
  );
  testWidgets(
    'teacher Christmas controls default to Interactive, free voices and effects',
    (tester) async {
      final api = _ControlledTeacherWorkspaceApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Christmas world settings'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(DropdownButton<String>),
              ),
            )
            .value,
        'interactive',
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Character voices'),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Sound effects'),
            )
            .value,
        isTrue,
      );
      expect(
        find.text(
          'Choose what feels comfortable. You can pause motion or turn sounds off.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'temporary teacher logout returns without replacing student login',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('focusMission.authToken', 'saved-student-token');
      await prefs.setString(
        'focusMission.authUser',
        '{"id":"student","role":"student"}',
      );
      final api = _ControlledTeacherWorkspaceApi();
      await tester.binding.setSurfaceSize(const Size(1440, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TeacherSessionScreen(
                      session: _session,
                      api: api,
                      persistSession: false,
                    ),
                  ),
                ),
                child: const Text('Student home'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Student home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TeacherSessionScreen), findsOneWidget);
      expect(prefs.getString('focusMission.authToken'), 'saved-student-token');
      await tester.tap(find.byIcon(Icons.logout_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('Student home'), findsOneWidget);
      expect(prefs.getString('focusMission.authToken'), 'saved-student-token');
      expect(
        prefs.getString('focusMission.authUser'),
        '{"id":"student","role":"student"}',
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [420.0, 1440.0]) {
    testWidgets(
      'home appearance preserves content and loaded learner at $width',
      (tester) async {
        final api = _ControlledTeacherWorkspaceApi();
        await _pumpTeacherScreen(tester, api);
        await tester.binding.setSurfaceSize(Size(width, 1800));
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pumpAndSettle();
        final loads = api.workspaceLoads;
        final panels = tester
            .widgetList<SoftPanel>(find.byType(SoftPanel))
            .toList();
        List<Color> canvas() {
          final container = find
              .descendant(
                of: find.byType(FocusScaffold).first,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Container &&
                      widget.decoration is BoxDecoration &&
                      (widget.decoration as BoxDecoration).gradient != null,
                ),
              )
              .first;
          return ((tester.widget<Container>(container).decoration
                          as BoxDecoration)
                      .gradient
                  as LinearGradient)
              .colors;
        }

        final lightCanvas = canvas();
        await tester.tap(find.byTooltip('Switch to dark mode'));
        await tester.pumpAndSettle();
        expect(canvas(), [const Color(0xFF18283D), const Color(0xFF22384F)]);
        expect(find.byTooltip('Switch to light mode'), findsOneWidget);
        expect(find.text('Student Alpha'), findsWidgets);
        expect(api.workspaceLoads, loads);
        final darkPanels = tester
            .widgetList<SoftPanel>(find.byType(SoftPanel))
            .toList();
        expect(darkPanels.length, panels.length);
        for (var i = 0; i < panels.length; i++) {
          expect(darkPanels[i].colors, panels[i].colors);
          expect(darkPanels[i].padding, panels[i].padding);
        }
        expect(
          Theme.of(
            tester.element(find.byType(AppearanceToggleButton)),
          ).brightness,
          Brightness.light,
        );
        await tester.tap(find.byTooltip('Switch to light mode'));
        await tester.pumpAndSettle();
        expect(canvas(), lightCanvas);
        expect(api.workspaceLoads, loads);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'marked download requires unit and half-term and resets term for a new year at $width',
      (tester) async {
        final api = _CertificationOverviewApi()..multipleUnits = true;
        await _pumpTeacherScreen(tester, api);
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('view_all_students_certification')),
        );
        await tester.pump();
        api.requests['student-a']!.complete([_overviewCertification()]);
        api.requests['student-b']!.complete([]);
        await tester.pumpAndSettle();
        final overview = tester.widget(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_AllStudentCertificationDialog',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => overview,
                  ),
                  child: const Text('Open roster'),
                ),
              ),
            ),
          ),
        );
        await tester.binding.setSurfaceSize(Size(width, 1400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open roster'));
        await tester.pumpAndSettle();
        // Choose-at-download remains available after the current term defaults.
        await _revealRosterControl(
          tester,
          find.byKey(const Key('student_half_term_all')),
        );
        await tester.tap(find.byKey(const Key('student_half_term_all')));
        await tester.pumpAndSettle();
        final button = find.byKey(
          const ValueKey('certification_pdf_zip_student-a'),
        );
        await _revealRosterControl(tester, button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final download = find.byKey(const Key('download_marked_archive'));
        expect(tester.widget<FilledButton>(download).onPressed, isNull);
        await tester.tap(
          find.byKey(const ValueKey('marked_archive_half_term_2026-2027')),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Autumn 1').last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester.widget<FilledButton>(download).onPressed,
          isNull,
          reason: 'Unit must be selected explicitly when several exist',
        );
        await tester.tap(find.byKey(const Key('marked_archive_unit')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Unit 11 - Business Online').last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.widget<FilledButton>(download).onPressed, isNotNull);
        expect(
          find.text('01/09/2026 to 23/10/2026 inclusive (UK dates)'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('marked_archive_year')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('2025-2026').last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.widget<FilledButton>(download).onPressed, isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(api.archivedStudents, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'default calendar enables all six periods and defaults to current half-term without a management save',
    (tester) async {
      final api = _CertificationOverviewApi()..calendarRevision = 0;
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      for (final season in ['Autumn', 'Spring', 'Summer']) {
        for (final part in [1, 2]) {
          final chip = find.byKey(ValueKey('student_half_term_$season $part'));
          await _revealRosterControl(tester, chip);
          expect(tester.widget<ChoiceChip>(chip).onSelected, isNotNull);
        }
      }
      await _revealRosterControl(
        tester,
        find.byKey(const Key('student_half_term_Autumn 2')),
      );
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const Key('student_half_term_Autumn 2')),
            )
            .selected,
        isTrue,
      );
      expect(
        find.text('England default · teaching plans and Essex calendar'),
        findsOneWidget,
      );
      final download = find.byKey(const Key('certification_pdf_zip_student-a'));
      await _revealRosterControl(tester, download);
      expect(find.text('Download Autumn 2 ZIP'), findsWidgets);
      await tester.tap(download);
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.archiveScopes, ['2026-2027/Autumn 2']);
      await tester.tap(find.byTooltip('Close certificate progress'));
      await tester.pumpAndSettle();
      api.archives['student-a']!.complete([80, 75, 3, 4]);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'missing school dates show management setup message without downloading',
    (tester) async {
      final api = _CertificationOverviewApi()..noCalendar = true;
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      final archive = find.byKey(
        const ValueKey('certification_pdf_zip_student-a'),
      );
      await _revealRosterControl(tester, archive);
      await tester.tap(archive);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Management must configure school half-term dates before downloading this report.',
        ),
        findsOneWidget,
      );
      expect(api.archivedStudents, isEmpty);
      expect(find.byKey(const Key('download_marked_archive')), findsNothing);
    },
  );
  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'selected half-term scopes ZIPs and keeps late-marked learners reachable at $width',
      (tester) async {
        final api = _CertificationOverviewApi();
        await _pumpTeacherScreen(tester, api);
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('view_all_students_certification')),
        );
        await tester.pump();
        api.requests['student-a']!.complete([
          _overviewCertification(
            updatedAt: '2026-04-11T23:30:00Z',
            updatedOn: '2026-04-12',
          ),
        ]);
        api.requests['student-b']!.complete([
          _overviewCertification(
            updatedAt: '2026-08-31T23:30:00Z',
            updatedOn: '2026-09-01',
          ),
        ]);
        await tester.pumpAndSettle();
        final overview = tester.widget(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_AllStudentCertificationDialog',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.binding.setSurfaceSize(Size(width, 1800));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => overview,
                  ),
                  child: const Text('Open students'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open students'));
        await tester.pumpAndSettle();
        final alpha = find.byKey(
          const ValueKey('certification_student_student-a'),
        );
        Future<void> tapVisible(Finder f) async {
          await _revealRosterControl(tester, f);
          await tester.tap(f);
          await tester.pump(const Duration(milliseconds: 400));
        }

        Future<void> choose(String key, String label) async {
          await tapVisible(find.byKey(Key(key)));
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        Future<void> term(String name) =>
            tapVisible(find.byKey(ValueKey('student_half_term_$name')));
        Finder rows() => find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'certification_student_',
              ),
        );
        Future<Key?> firstRowKey() async {
          final scrollable = tester.state<ScrollableState>(
            find.descendant(
              of: find.byKey(const Key('student_certification_scroll')),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            ),
          );
          scrollable.position.jumpTo(0);
          await tester.pump();
          for (
            var attempt = 0;
            rows().evaluate().isEmpty && attempt < 30;
            attempt++
          ) {
            scrollable.position.jumpTo(scrollable.position.pixels + 200);
            await tester.pump();
          }
          return tester.widget(rows().first).key;
        }

        for (final name in [
          'Autumn 1',
          'Autumn 2',
          'Spring 1',
          'Spring 2',
          'Summer 1',
          'Summer 2',
        ]) {
          await term(name);
          expect(
            find.text('2 of 2 assigned students'),
            findsOneWidget,
            reason:
                'Submission period must not hide students with later updates',
          );
          expect(
            tester
                .widget<ChoiceChip>(
                  find.byKey(ValueKey('student_half_term_$name')),
                )
                .selected,
            isTrue,
          );
        }
        expect(
          await firstRowKey(),
          const ValueKey('certification_student_student-a'),
        );
        await choose('student_update_sort', 'Latest updated first');
        expect(
          await firstRowKey(),
          const ValueKey('certification_student_student-b'),
        );
        await choose('student_update_year_2026-2027', '2025-2026');
        await term('Summer 1');
        await _revealRosterControl(
          tester,
          find.text(
            'Summer 1 · 12/04/2026 – 28/05/2026 · fully marked in this half-term',
          ),
        );
        expect(find.text('2 of 2 assigned students'), findsOneWidget);
        await choose('student_update_year_2025-2026', '2026-2027');
        await term('Autumn 1');
        final button = find.byKey(const Key('certification_pdf_zip_student-a'));
        await _revealRosterControl(tester, button);
        expect(
          find.descendant(
            of: button,
            matching: find.text('Download Autumn 1 ZIP'),
          ),
          findsOneWidget,
        );
        // WHY: A late options response must retain the period clicked, even
        // when the teacher switches to Autumn 2 while that request is pending.
        final options = await api.fetchMarkedWorkExportOptions(
          token: _session.token,
          studentId: 'student-a',
        );
        api.delayedArchiveOptions = Completer<MarkedWorkExportOptions>();
        await tester.tap(button);
        await tester.pump();
        await term('Autumn 2');
        api.delayedArchiveOptions!.complete(options);
        await tester.pump();
        expect(api.archiveScopes, ['2026-2027/Autumn 1']);
        expect(
          find.byKey(const Key('marked_archive_half_term_2026-2027')),
          findsNothing,
          reason: 'A selected half-term must not be requested again',
        );
        api.archives['student-a']!.complete([0x50, 0x4b, 3, 4]);
        await tester.pumpAndSettle();
        api.archives.remove('student-a');
        api.delayedArchiveOptions = null;
        await _revealRosterControl(tester, button);
        expect(
          find.descendant(
            of: button,
            matching: find.text('Download Autumn 2 ZIP'),
          ),
          findsOneWidget,
        );
        await tester.tap(button);
        await tester.pump();
        expect(api.archiveScopes, ['2026-2027/Autumn 1', '2026-2027/Autumn 2']);
        api.archives['student-a']!.complete([0x50, 0x4b, 3, 4]);
        await tester.pumpAndSettle();
        api.multipleUnits = true;
        await _revealRosterControl(tester, button);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('marked_archive_year')), findsNothing);
        expect(
          find.byKey(const Key('marked_archive_half_term_2026-2027')),
          findsNothing,
        );
        final confirm = find.byKey(const Key('download_marked_archive'));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.tap(find.byKey(const Key('marked_archive_unit')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Unit 11 - Business Online').last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
        expect(
          find.descendant(
            of: confirm,
            matching: find.text('Download Autumn 2 ZIP'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        // WHY: Never export different dates from those the teacher saw.
        api.delayedArchiveOptions = Completer<MarkedWorkExportOptions>()
          ..complete(
            MarkedWorkExportOptions(
              units: options.units,
              calendars: [
                for (final c in options.calendars)
                  SchoolReportingCalendar(
                    academicYear: c.academicYear,
                    revision: c.revision + 1,
                    halfTerms: c.halfTerms,
                  ),
              ],
            ),
          );
        await _revealRosterControl(tester, button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(api.archiveScopes.length, 2);
        expect(
          find.text(
            'School dates changed. Refresh saved dates before downloading.',
          ),
          findsOneWidget,
        );
        await _revealRosterControl(tester, alpha);
        expect(
          find.descendant(
            of: alpha,
            matching: find.text('1/6 passed · 17% complete'),
          ),
          findsOneWidget,
        );
        await _revealRosterControl(tester, find.byType(TextField));
        await tester.enterText(find.byType(TextField), 'Alpha');
        await tester.pumpAndSettle();
        expect(find.text('1 of 2 assigned students'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();
        await tapVisible(find.byKey(const Key('student_half_term_all')));
        expect(find.text('2 of 2 assigned students'), findsOneWidget);
        expect(api.archivedStudents, ['student-a', 'student-a']);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'half-term buttons remain reachable on short screens and enlarged text at $width',
      (tester) async {
        final api = _CertificationOverviewApi();
        await _pumpTeacherScreen(tester, api);
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('view_all_students_certification')),
        );
        await tester.pump();
        for (final request in api.requests.values) {
          request.complete([
            _overviewCertification(
              updatedAt: '2026-09-01T12:00:00Z',
              updatedOn: '2026-09-01',
            ),
          ]);
        }
        await tester.pumpAndSettle();
        final overview = tester.widget(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_AllStudentCertificationDialog',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.binding.setSurfaceSize(
          Size(width, width == 320 ? 640 : 1000),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(width == 320 ? 2 : 1)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => overview,
                  ),
                  child: const Text('Open students'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open students'));
        await tester.pumpAndSettle();
        final close = find.byTooltip('Close certificate progress');
        expect(close.hitTestable(), findsOneWidget);
        for (final period in [
          'Autumn 1',
          'Autumn 2',
          'Spring 1',
          'Spring 2',
          'Summer 1',
          'Summer 2',
        ]) {
          final button = find.byKey(ValueKey('student_half_term_$period'));
          await _revealRosterControl(tester, button);
          expect(button.hitTestable(), findsOneWidget);
          expect(
            find.descendant(of: button, matching: find.text(period)),
            findsOneWidget,
          );
          expect(close.hitTestable(), findsOneWidget);
        }
        final autumn = find.byKey(const ValueKey('student_half_term_Autumn 1'));
        await _revealRosterControl(tester, autumn);
        await tester.tap(autumn);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(autumn).selected, isTrue);
        expect(tester.takeException(), isNull);
        await _revealRosterControl(
          tester,
          find.text('2 of 2 assigned students'),
        );
        expect(find.text('2 of 2 assigned students'), findsOneWidget);
        await _revealRosterControl(
          tester,
          find.byKey(const Key('student_update_sort')),
        );
        await tester.tap(find.byKey(const Key('student_update_sort')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Latest updated first').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(find.text('All students · Certificate progress'), findsNothing);
      },
    );
  }
  testWidgets(
    'school calendar failure can retry and missing dates never invent periods',
    (tester) async {
      final api = _CertificationOverviewApi()..calendarFailure = true;
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      expect(
        find.text('School half-term dates could not be loaded.'),
        findsOneWidget,
      );
      for (final season in ['Autumn', 'Spring', 'Summer']) {
        for (final part in [1, 2]) {
          final button = find.byKey(
            ValueKey('student_half_term_$season $part'),
          );
          expect(button, findsOneWidget);
          expect(tester.widget<ChoiceChip>(button).onSelected, isNull);
        }
      }
      api.calendarFailure = false;
      api.noCalendar = true;
      await tester.tap(find.text('Retry dates'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Set all six once: Management → School half-term dates. Then refresh saved dates here.',
        ),
        findsOneWidget,
      );
      for (final season in ['Autumn', 'Spring', 'Summer']) {
        for (final part in [1, 2]) {
          final button = find.byKey(
            ValueKey('student_half_term_$season $part'),
          );
          expect(button, findsOneWidget);
          expect(tester.widget<ChoiceChip>(button).onSelected, isNull);
        }
      }
      expect(find.text('2 of 2 assigned students'), findsOneWidget);
      api.noCalendar = false;
      await tester.tap(find.byKey(const Key('refresh_school_term_dates')));
      await tester.pumpAndSettle();
      for (final season in ['Autumn', 'Spring', 'Summer']) {
        for (final part in [1, 2]) {
          expect(
            tester
                .widget<ChoiceChip>(
                  find.byKey(ValueKey('student_half_term_$season $part')),
                )
                .onSelected,
            isNotNull,
          );
        }
      }
    },
  );

  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'available objective filter combines with half-term and search at $width',
      (tester) async {
        final api = _CertificationOverviewApi();
        await _pumpTeacherScreen(tester, api);
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('view_all_students_certification')),
        );
        await tester.pump();
        api.requests['student-a']!.complete([
          _overviewCertification(
            updatedAt: '2026-09-15T12:00:00Z',
            updatedOn: '2026-09-15',
          ),
        ]);
        api.requests['student-b']!.complete([
          SubjectCertificationSummary.fromJson({
            'subjectId': 'science',
            'subjectName': 'Science',
            'requiredTaskCodes': ['D12', 'P20', 'M12'],
            'passedTaskCodes': [],
            'evidenceRows': [],
            'latestWorkUpdatedAt': '2026-11-10T12:00:00Z',
            'latestWorkUpdatedOn': '2026-11-10',
          }),
        ]);
        await tester.pumpAndSettle();
        final overview = tester.widget(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_AllStudentCertificationDialog',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.binding.setSurfaceSize(Size(width, 1800));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => overview,
                  ),
                  child: const Text('Open students'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open students'));
        await tester.pumpAndSettle();
        final objective = find.byKey(const Key('student_objective_filter'));
        final field = tester.widget<DropdownButtonFormField<String>>(objective);
        final dropdown = find.descendant(
          of: objective,
          matching: find.byType(DropdownButton<String>),
        );
        expect(
          tester
              .widget<DropdownButton<String>>(dropdown)
              .items!
              .map((item) => item.value),
          ['all', 'P1', 'P2', 'P3', 'P10', 'P20', 'M4', 'M12', 'D1', 'D12'],
        );
        expect(field.onChanged, isNotNull);
        Future<void> choose(String label) async {
          await _revealRosterControl(tester, objective);
          await tester.tap(objective);
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        await choose('P2');
        expect(find.text('1 of 2 assigned students'), findsOneWidget);
        await _revealRosterControl(
          tester,
          find.byKey(const Key('certification_student_student-a')),
        );
        expect(find.text('1/6 passed · 17% complete'), findsOneWidget);
        expect(find.text('P2 · Pending'), findsOneWidget);
        expect(find.text('P1 · 86%'), findsNothing);
        expect(
          find.byKey(const Key('certification_step_student-a_business_P10')),
          findsOneWidget,
        );
        await _revealRosterControl(
          tester,
          find.byKey(const Key('student_half_term_Autumn 2')),
        );
        await tester.tap(find.byKey(const Key('student_half_term_Autumn 2')));
        await tester.pumpAndSettle();
        expect(
          find.text('1 of 2 assigned students'),
          findsOneWidget,
          reason: 'ZIP period does not hide an objective-matching student',
        );
        await choose('P20');
        expect(find.text('1 of 2 assigned students'), findsOneWidget);
        final search = find.widgetWithText(
          TextField,
          'Search students or year group',
        );
        await _revealRosterControl(tester, search);
        await tester.enterText(search, 'no matching learner');
        await tester.pumpAndSettle();
        expect(find.text('0 of 2 assigned students'), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        await choose('All learning objectives');
        await _revealRosterControl(
          tester,
          find.byKey(const Key('student_half_term_all')),
        );
        await tester.tap(find.byKey(const Key('student_half_term_all')));
        await tester.pumpAndSettle();
        expect(find.text('2 of 2 assigned students'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'teacher school calendar API uses authorized read route and parses exact dates',
    () async {
      var status = 200;
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(request.url.path, '/api/teacher/school-reporting-calendars');
          expect(request.headers['Authorization'], 'Bearer ${_session.token}');
          return http.Response(
            status == 200
                ? jsonEncode({
                    'calendars': [
                      {
                        'academicYear': '2026-2027',
                        'revision': 3,
                        'halfTerms': [
                          {
                            'name': 'Autumn 1',
                            'startDate': '2026-09-08',
                            'endDate': '2026-10-21',
                          },
                        ],
                      },
                    ],
                  })
                : '{"message":"Forbidden"}',
            status,
          );
        }),
      );
      final calendars = await api.fetchTeacherReportingCalendars(
        token: _session.token,
      );
      expect(calendars.single.halfTerms.single.startDate, '2026-09-08');
      expect(calendars.single.halfTerms.single.endDate, '2026-10-21');
      status = 403;
      await expectLater(
        api.fetchTeacherReportingCalendars(token: _session.token),
        throwsA(isA<FocusMissionApiException>()),
      );
    },
  );

  test(
    'teacher copy API downloads PDF and rejects invalid or denied responses',
    () async {
      var response = http.Response(
        '%PDF-1.7 fixture',
        200,
        headers: {'content-type': 'application/pdf'},
      );
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/teacher/students/student-a/teacher-copy.pdf',
          );
          expect(request.headers['Authorization'], 'Bearer ${_session.token}');
          return response;
        }),
      );
      Future<List<int>> download() => api.exportStudentTeacherPdf(
        token: _session.token,
        studentId: 'student-a',
      );
      expect(ascii.decode(await download()), startsWith('%PDF-'));
      for (final invalid in [
        http.Response('<html>Proxy</html>', 200),
        http.Response('bad', 200, headers: {'content-type': 'application/pdf'}),
        http.Response('{"message":"Denied"}', 403),
      ]) {
        response = invalid;
        await expectLater(download(), throwsA(isA<FocusMissionApiException>()));
      }
    },
  );

  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'all three student-row downloads fit $width with independent teacher retry',
      (tester) async {
        final api = _CertificationOverviewApi();
        await _pumpTeacherScreen(tester, api);
        api.supplementalByStudent['student-a']!.complete(
          _supplementalFor('student-a', 'Ready'),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('view_all_students_certification')),
        );
        await tester.pump();
        api.requests['student-a']!.complete([_overviewCertification()]);
        api.requests['student-b']!.complete([]);
        await tester.pumpAndSettle();
        // WHY: Test the actual dialog at phone width independently of unrelated
        // teacher timetable panels that remain behind the modal route.
        final overview = tester.widget(
          find.byWidgetPredicate(
            (widget) =>
                widget.runtimeType.toString() ==
                '_AllStudentCertificationDialog',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => overview,
                  ),
                  child: const Text('Open students'),
                ),
              ),
            ),
          ),
        );
        await tester.binding.setSurfaceSize(Size(width, 1400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open students'));
        await tester.pumpAndSettle();
        final row = find.byKey(
          const ValueKey('certification_student_student-a'),
        );
        await _revealRosterControl(tester, row);
        for (final label in [
          'Teacher copy (PDF)',
          'Student copy (editable PPTX)',
          'Download Autumn 2 ZIP',
        ]) {
          expect(
            find.descendant(of: row, matching: find.text(label)),
            findsOneWidget,
          );
        }
        final teacher = find.byKey(
          const ValueKey('certification_teacher_pdf_student-a'),
        );
        await _revealRosterControl(tester, teacher);
        await tester.pumpAndSettle();
        await tester.tap(teacher);
        await tester.pump();
        expect(api.teacherCopyStudents, ['student-a']);
        expect(tester.widget<OutlinedButton>(teacher).onPressed, isNull);
        for (final key in [
          'certification_download_student-a',
          'certification_pdf_zip_student-a',
        ]) {
          expect(
            tester.widget<OutlinedButton>(find.byKey(ValueKey(key))).onPressed,
            isNotNull,
          );
        }
        api.teacherCopies['student-a']!.completeError(
          const FocusMissionApiException('Teacher PDF unavailable'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Teacher PDF unavailable'), findsOneWidget);
        api.teacherCopies.remove('student-a');
        await _revealRosterControl(tester, teacher);
        await tester.tap(teacher);
        await tester.pump();
        expect(api.teacherCopyStudents, ['student-a', 'student-a']);
        await tester.tap(find.byTooltip('Close certificate progress'));
        await tester.pumpAndSettle();
        api.teacherCopies['student-a']!.complete(ascii.encode('%PDF-1.7'));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'PDF ZIP API keeps binary bytes and reports invalid/error responses',
    () async {
      var response = http.Response.bytes(
        [0x50, 0x4b, 3, 4, 0, 255],
        200,
        headers: {'content-type': 'application/zip'},
      );
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/teacher/students/student-a/task-focus-work.zip',
          );
          expect(request.headers['Authorization'], 'Bearer ${_session.token}');
          return response;
        }),
      );
      Future<List<int>> download() => api.exportStudentWorkArchive(
        token: _session.token,
        studentId: 'student-a',
      );
      expect(await download(), [0x50, 0x4b, 3, 4, 0, 255]);
      response = http.Response('{"message":"No current work"}', 404);
      await expectLater(
        download(),
        throwsA(
          isA<FocusMissionApiException>().having(
            (e) => e.message,
            'message',
            'No current work',
          ),
        ),
      );
      response = http.Response(
        '<html>Proxy</html>',
        200,
        headers: {'content-type': 'text/html'},
      );
      await expectLater(download(), throwsA(isA<FocusMissionApiException>()));
    },
  );

  testWidgets(
    'PDF ZIP button has its own loading, retry and late-response handling',
    (tester) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.complete([]);
      await tester.pump(const Duration(milliseconds: 400));
      await _revealRosterControl(
        tester,
        find.byKey(const Key('student_half_term_all')),
      );
      await tester.tap(find.byKey(const Key('student_half_term_all')));
      await tester.pump(const Duration(milliseconds: 400));
      final alpha = find.byKey(
        const ValueKey('certification_pdf_zip_student-a'),
      );
      final beta = find.byKey(
        const ValueKey('certification_pdf_zip_student-b'),
      );
      await _revealRosterControl(tester, alpha);
      await tester.tap(alpha);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('download_marked_archive')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.byKey(const ValueKey('marked_archive_half_term_2026-2027')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Autumn 1').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('download_marked_archive')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.archivedStudents, ['student-a']);
      expect(tester.widget<OutlinedButton>(alpha).onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.scrollUntilVisible(
        beta,
        150,
        scrollable: find
            .descendant(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget.runtimeType.toString() ==
                    '_AllStudentCertificationDialog',
              ),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            )
            .first,
      );
      expect(tester.widget<OutlinedButton>(beta).onPressed, isNotNull);
      await tester.ensureVisible(alpha);
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('certification_download_student-a')),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text('Preparing ZIP…'), findsOneWidget);
      api.archives['student-a']!.completeError(
        const FocusMissionApiException('ZIP could not be prepared'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('ZIP could not be prepared'), findsOneWidget);
      api.archives.remove('student-a');
      await tester.ensureVisible(alpha);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(alpha);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('download_marked_archive')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.byKey(const ValueKey('marked_archive_half_term_2026-2027')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Autumn 1').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('download_marked_archive')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.archivedStudents, ['student-a', 'student-a']);
      expect(find.text('ZIP could not be prepared'), findsNothing);
      await tester.tap(find.byTooltip('Close certificate progress'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      api.archives['student-a']!.complete([0x50, 0x4b, 3, 4]);
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'PowerPoint API preserves bytes and rejects error or non-PowerPoint responses',
    () async {
      const mime =
          'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      var response = http.Response.bytes(
        [0x50, 0x4b, 3, 4, 0, 255],
        200,
        headers: {'content-type': mime},
      );
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/teacher/students/student-a/consolidation.pptx',
          );
          expect(request.headers['Authorization'], 'Bearer ${_session.token}');
          return response;
        }),
      );
      Future<List<int>> download() => api.exportStudentPowerpoint(
        token: _session.token,
        studentId: 'student-a',
      );
      expect(await download(), [0x50, 0x4b, 3, 4, 0, 255]);
      response = http.Response('{"message":"Access denied"}', 403);
      await expectLater(
        download(),
        throwsA(
          isA<FocusMissionApiException>().having(
            (e) => e.message,
            'message',
            'Access denied',
          ),
        ),
      );
      response = http.Response(
        '<html>Proxy error</html>',
        200,
        headers: {'content-type': 'text/html'},
      );
      await expectLater(download(), throwsA(isA<FocusMissionApiException>()));
      response = http.Response.bytes(
        [1, 2],
        200,
        headers: {'content-type': mime},
      );
      await expectLater(download(), throwsA(isA<FocusMissionApiException>()));
    },
  );

  testWidgets(
    'student Download handles independent busy, retry and closed dialog states',
    (tester) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      final alpha = find.byKey(
        const ValueKey('certification_download_student-a'),
      );
      final beta = find.byKey(
        const ValueKey('certification_download_student-b'),
      );
      await _revealRosterControl(tester, alpha);
      await tester.tap(alpha);
      await tester.pump();
      expect(api.exportedStudents, ['student-a']);
      expect(tester.widget<OutlinedButton>(alpha).onPressed, isNull);
      await tester.scrollUntilVisible(
        beta,
        150,
        scrollable: find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      expect(tester.widget<OutlinedButton>(beta).onPressed, isNotNull);
      await tester.ensureVisible(alpha);
      await tester.pump();
      expect(find.text('Preparing…'), findsOneWidget);
      api.exports['student-a']!.completeError(
        const FocusMissionApiException('Synthetic export outage'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Synthetic export outage'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(alpha).onPressed, isNotNull);
      api.exports.remove('student-a');
      await tester.tap(alpha);
      await tester.pump();
      expect(api.exportedStudents, ['student-a', 'student-a']);
      expect(find.text('Synthetic export outage'), findsNothing);
      await tester.tap(find.byTooltip('Close certificate progress'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      api.exports['student-a']!.complete([0x50, 0x4b, 3, 4]);
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'student roster preserves saved avatar and supports older responses',
    () {
      final student = StudentSummary.fromJson({
        'id': 'avatar-student',
        'name': 'Sample Student',
        'avatar': 'https://example.invalid/saved-profile.png',
      });
      expect(student.avatar, 'https://example.invalid/saved-profile.png');
      expect(StudentSummary.fromJson({'id': 'legacy-student'}).avatar, isNull);
    },
  );

  const orderedCodes = [
    'P1',
    'P2',
    'P3',
    'P4',
    'P5',
    'P6',
    'P7',
    'P10',
    'M1',
    'M2',
    'M3',
    'M4',
    'D1',
    'D2',
  ];
  for (var completed = 0; completed <= orderedCodes.length; completed++) {
    testWidgets('certification bar fills $completed of 14 ordered steps', (
      tester,
    ) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready for review'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([
        SubjectCertificationSummary.fromJson({
          'subjectId': 'business',
          'subjectName': 'Business',
          'requiredTaskCodes': orderedCodes.reversed.toList(),
          'passedTaskCodes': orderedCodes.take(completed).toList(),
          'completionPercentage': (completed / orderedCodes.length * 100)
              .round(),
        }),
      ]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      final progress = find.byKey(
        const ValueKey('certification_progress_student-a_business'),
      );
      await _revealRosterControl(tester, progress);
      final steps = tester
          .widgetList<LinearProgressIndicator>(
            find.descendant(
              of: progress,
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .toList();
      expect(steps.map((step) => step.semanticsLabel), orderedCodes);
      expect(steps.where((step) => step.value == 1), hasLength(completed));
      for (var index = 0; index < orderedCodes.length; index++) {
        expect(steps[index].value, index < completed ? 1 : 0);
        expect(steps[index].color, const Color(0xFF157347));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('out-of-order passes fill their own steps without filling gaps', (
    tester,
  ) async {
    final api = _CertificationOverviewApi();
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalFor('student-a', 'Ready for review'),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('view_all_students_certification')));
    await tester.pump();
    api.requests['student-a']!.complete([
      SubjectCertificationSummary.fromJson({
        'subjectId': 'business',
        'subjectName': 'Business',
        'requiredTaskCodes': ['D1', 'M1', 'P2', 'P1'],
        'passedTaskCodes': ['D1', 'P1'],
        'completionPercentage': 50,
      }),
    ]);
    api.requests['student-b']!.complete([]);
    await tester.pumpAndSettle();
    await _revealRosterControl(
      tester,
      find.byKey(const ValueKey('certification_progress_student-a_business')),
    );
    final steps = tester.widgetList<LinearProgressIndicator>(
      find.descendant(
        of: find.byKey(
          const ValueKey('certification_progress_student-a_business'),
        ),
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(steps.map((step) => step.semanticsLabel), ['P1', 'P2', 'M1', 'D1']);
    expect(steps.map((step) => step.value), [1, 0, 0, 1]);
  });

  testWidgets(
    'all students shows ordered server evidence and existing colours',
    (tester) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready for review'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      expect(api.requestedStudents, ['student-a', 'student-b']);
      final dialog = find.byType(Dialog);
      for (final id in ['student-a', 'student-b']) {
        final student = find.byKey(ValueKey('certification_student_$id'));
        await _revealRosterControl(tester, student);
        expect(
          find.descendant(
            of: student,
            matching: find.text('Loading certification progress…'),
          ),
          findsOneWidget,
        );
      }
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      final alpha = find.byKey(
        const ValueKey('certification_student_student-a'),
      );
      await _revealRosterControl(tester, alpha);
      expect(
        find.descendant(
          of: alpha,
          matching: find.text('1/6 passed · 17% complete'),
        ),
        findsOneWidget,
      );
      final avatar = tester.widget<AvatarBadge>(
        find.byKey(const ValueKey('certification_avatar_student-a')),
      );
      expect(avatar.imageUrl, _students.first.avatar);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('certification_avatar_student-b')),
        150,
        scrollable: find.descendant(
          of: dialog,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      expect(
        tester
            .widget<AvatarBadge>(
              find.byKey(const ValueKey('certification_avatar_student-b')),
            )
            .imageUrl,
        isNull,
      );
      await tester.ensureVisible(alpha);
      await tester.pump();
      final progress = find.byKey(
        const ValueKey('certification_progress_student-a_business'),
      );
      expect(
        tester.getSize(progress).width,
        closeTo(tester.getSize(alpha).width - 32, 0.01),
      );
      final steps = tester
          .widgetList<LinearProgressIndicator>(
            find.descendant(
              of: progress,
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .toList();
      expect(steps.map((step) => step.semanticsLabel), [
        'P1',
        'P2',
        'P3',
        'P10',
        'M4',
        'D1',
      ]);
      expect(steps.map((step) => step.value), [1, 0, 0, 0, 0, 0]);
      final labels = ['P1 · 86%', 'P2 · Pending', 'P3', 'P10', 'M4', 'D1'];
      final chips = find.descendant(of: alpha, matching: find.byType(Wrap));
      final wrap = tester.widget<Wrap>(chips.last);
      final chipLabels = wrap.children.map((child) {
        final texts = find.descendant(
          of: find.byWidget(child),
          matching: find.byType(Text),
        );
        return tester.widget<Text>(texts).data;
      }).toList();
      expect(chipLabels, labels);
      for (final entry in {
        'P1 · 86%': const Color(0xFFE8FFF0),
        'P2 · Pending': const Color(0xFFFFF7E5),
        'P3': const Color(0xFFFFF0F0),
        'P10': const Color(0xFFF5F8FF),
      }.entries) {
        final label = find.descendant(
          of: alpha,
          matching: find.text(entry.key),
        );
        final container = tester.widget<Container>(
          find.ancestor(of: label, matching: find.byType(Container)).first,
        );
        expect((container.decoration as BoxDecoration).color, entry.value);
      }
      final passedTooltip = find.descendant(
        of: alpha,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip && widget.message!.contains('Completed:'),
        ),
      );
      expect(
        tester.widget<Tooltip>(passedTooltip).message,
        'Theory and Assessment A passed.\nCompleted: 01/12/2026',
      );
      await tester.scrollUntilVisible(
        find.text('No certification objectives set yet.'),
        150,
        scrollable: find.descendant(
          of: dialog,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      expect(find.text('No certification objectives set yet.'), findsOneWidget);
      // WHY: The responsive roster scrolls its search controls with the cards.
      await tester.scrollUntilVisible(
        find.byType(TextField),
        -200,
        scrollable: find.descendant(
          of: dialog,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'year 11');
      await tester.pump();
      expect(find.text('1 of 2 assigned students'), findsOneWidget);
      expect(alpha, findsNothing);
      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.pump();
      await _revealRosterControl(
        tester,
        find.text('No students match your search.'),
      );
      expect(find.text('No students match your search.'), findsOneWidget);
      await _revealRosterControl(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), '');
      final overview = tester.widget<StatefulWidget>(
        find
            .ancestor(
              of: dialog,
              matching: find.byWidgetPredicate(
                (widget) => widget is StatefulWidget,
              ),
            )
            .first,
      );
      await tester.tap(find.byTooltip('Close certificate progress'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      // WHY: Viewing the whole roster must preserve the selected learner.
      expect(find.text('Student Alpha'), findsWidgets);
      expect(api.supplementalByStudent.keys, ['student-a']);
      // WHY: Isolate this view's phone layout from the workspace's unrelated
      // timetable, as the existing compact-panel tests do below.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: overview),
        ),
      );
      for (final width in [320.0, 390.0, 768.0, 1440.0]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width px overview');
        await _revealRosterControl(tester, find.text('P1 · 86%'));
        await _revealRosterControl(tester, find.text('P1 · 86%'));
        expect(find.text('P1 · 86%'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'all students keeps partial errors distinct and retries one row',
    (tester) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready for review'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.completeError(Exception('Synthetic outage'));
      await tester.pumpAndSettle();
      await _revealRosterControl(tester, find.text('P1 · 86%'));
      expect(find.text('P1 · 86%'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Certification progress could not be loaded.'),
        150,
        scrollable: find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      expect(
        find.text('Certification progress could not be loaded.'),
        findsOneWidget,
      );
      expect(find.text('No certification objectives set yet.'), findsNothing);
      api.requests.remove('student-b');
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(api.requestedStudents, ['student-a', 'student-b', 'student-b']);
      api.requests['student-b']!.complete([]);
      await tester.pumpAndSettle();
      expect(
        find.text('Certification progress could not be loaded.'),
        findsNothing,
      );
      expect(find.text('No certification objectives set yet.'), findsOneWidget);
      await _revealRosterControl(tester, find.text('P1 · 86%'));
      expect(find.text('P1 · 86%'), findsOneWidget);
    },
  );

  testWidgets(
    'closing all students while loading safely ignores late results',
    (tester) async {
      final api = _CertificationOverviewApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalFor('student-a', 'Ready for review'),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('view_all_students_certification')),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Close certificate progress'));
      await tester.pump(const Duration(milliseconds: 300));
      api.requests['student-a']!.complete([_overviewCertification()]);
      api.requests['student-b']!.completeError(Exception('Synthetic outage'));
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Tests & Exams opens the selected learner library', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi(scheduled: true);
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalWithDraftMissions(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch student'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Student Beta').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    api.supplementalByStudent['student-b']!.complete(
      _supplementalFor('student-b', 'Beta ready'),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(const Key('open_tests_exams'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final library = tester.widget<StandalonePaperLibraryScreen>(
      find.byType(StandalonePaperLibraryScreen),
    );
    expect(library.student.id, 'student-b');
    // WHY: Both the heading and the learner selector retain the selected learner.
    expect(
      find.descendant(
        of: find.byType(StandalonePaperLibraryScreen),
        matching: find.text('Student Beta'),
      ),
      findsNWidgets(2),
    );
    expect(
      find.text('Select a paper, edit the draft or preview either copy here.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final label in ['Objective', 'Theory', 'Essay']) {
    testWidgets('Create $label carries the selected lesson into its builder', (
      tester,
    ) async {
      final api = _ControlledTeacherWorkspaceApi(scheduled: true);
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalWithDraftMissions(),
      );
      await tester.pumpAndSettle();
      final button = find.text('Create $label');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Build $label Mission'), findsOneWidget);
      expect(find.text('Generate $label Draft'), findsOneWidget);
      expect(find.text('Student Alpha'), findsWidgets);
      expect(find.text('Business'), findsWidgets);
      expect(find.text('Change mission date'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final kind in ['Test', 'Exam']) {
    testWidgets('Create $kind still opens its dedicated paper workflow', (
      tester,
    ) async {
      final api = _ControlledTeacherWorkspaceApi(scheduled: true);
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        _supplementalWithDraftMissions(),
      );
      await tester.pumpAndSettle();
      final button = find.text('Create $kind');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Continue with 1 student'), findsOneWidget);
      await tester.tap(find.text('Continue with 1 student'));
      await tester.pumpAndSettle();
      expect(
        find.byType(
          kind == 'Test' ? StandaloneTestScreen : StandaloneExamScreen,
        ),
        findsOneWidget,
      );
      expect(find.text('Build Objective Mission'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('quick-create toolbar wraps on phones and keeps Select drafts', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi(scheduled: true);
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalWithDraftMissions(),
    );
    await tester.pumpAndSettle();
    for (final label in [
      'Create Objective',
      'Create Theory',
      'Create Essay',
      'Create Test',
      'Create Exam',
      'Select drafts',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    final select = find.text('Select drafts');
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(find.text('Selecting drafts'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Exercise the actual toolbar independently of the timetable's layout.
    final toolbarFinder = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_DraftMissionToolbar',
    );
    final toolbar = tester.widget(toolbarFinder);
    for (final width in [320.0, 390.0, 768.0]) {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Padding(padding: const EdgeInsets.all(16), child: toolbar),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Toolbar at $width px');
      for (final label in [
        'Create Objective',
        'Create Theory',
        'Create Essay',
        'Create Test',
        'Create Exam',
        'Selecting drafts',
      ]) {
        final bounds = tester.getRect(find.text(label));
        expect(bounds.left, greaterThanOrEqualTo(16));
        expect(bounds.right, lessThanOrEqualTo(width - 16));
      }
    }
  });

  test('workspace requests run in two parallel dependency waves', () async {
    final paths = <String>[];
    final api = FocusMissionApi(
      client: MockClient((request) async {
        paths.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer synthetic-token');
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return http.Response(
          jsonEncode(_responseForPath(request.url.path)),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    final stopwatch = Stopwatch()..start();

    final workspace = await api.loadTeacherWorkspace(
      session: _session,
      selectedStudentId: 'student-b',
      dateKey: '2026-09-24',
    );
    stopwatch.stop();

    expect(workspace.selectedStudent.id, 'student-b');
    expect(paths, hasLength(10));
    expect(
      stopwatch.elapsed,
      lessThan(const Duration(milliseconds: 500)),
      reason: 'Ten 80 ms reads should complete as two dependency waves.',
    );
  });

  test(
    'essential workspace completes without requesting secondary panels',
    () async {
      final paths = <String>[];
      final api = FocusMissionApi(
        client: MockClient((request) async {
          paths.add(request.url.path);
          return http.Response(
            jsonEncode(_responseForPath(request.url.path)),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final workspace = await api.loadTeacherWorkspace(
        session: _session,
        selectedStudentId: 'student-a',
        includeSupplementalData: false,
      );

      expect(workspace.selectedStudent.id, 'student-a');
      expect(paths, hasLength(4));
      expect(paths.where((path) => path.contains('/results')), isEmpty);
      expect(paths.where((path) => path.endsWith('/notifications')), isEmpty);
      expect(workspace.studentResults, isEmpty);
    },
  );

  testWidgets('core teacher controls render before supplemental data', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);

    expect(find.text('Student Alpha'), findsOneWidget);
    expect(find.text('Year 10 · 10 XP'), findsOneWidget);
    expect(find.text('Switch student'), findsOneWidget);
    expect(
      find.text(
        'Workspace ready. Loading reviews and history in the background...',
      ),
      findsOneWidget,
    );

    api.supplementalByStudent['student-a']!.complete(
      _supplementalFor('student-a', 'Alpha review ready'),
    );
    await tester.pump();

    expect(find.text('Alpha review ready'), findsWidgets);
    expect(find.textContaining('Loading reviews and history'), findsNothing);
  });

  testWidgets('student context stays compact and wraps at narrow widths', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalFor('student-a', 'Ready'),
    );
    await tester.pump();

    final contextFinder = find.byKey(
      const Key('teacher_student_lesson_context'),
    );
    final contextCard = tester.widget(contextFinder);
    expect(tester.getSize(contextFinder).height, lessThan(260));
    expect(find.text('Selected Student'), findsNothing);
    expect(find.text('Student year group'), findsNothing);
    for (final label in [
      'Switch student',
      'Add student',
      'Open analytics',
      'Task Focus work',
      'Qualification Review',
      'Student Results',
      'Save',
    ]) {
      expect(
        find.descendant(of: contextFinder, matching: find.text(label)),
        findsOneWidget,
      );
    }

    for (final width in [320.0, 390.0, 768.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: contextCard,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'Context at $width px');
      final bounds = tester.getRect(contextFinder);
      expect(bounds.right, lessThanOrEqualTo(width - 24));
      // Text wraps more at narrow widths; require every control to remain
      // within the card rather than imposing a fixed mobile height.
      expect(bounds.bottom, lessThanOrEqualTo(900));
      for (final label in [
        'Switch student',
        'Add student',
        'Open analytics',
        'Task Focus work',
        'Qualification Review',
        'Student Results',
        'Save',
      ]) {
        final button = tester.getRect(find.text(label));
        expect(button.right, lessThanOrEqualTo(bounds.right));
        expect(button.left, greaterThanOrEqualTo(bounds.left));
      }
    }
  });

  testWidgets('compact lower panels preserve certification evidence and wrap', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi(
      certifications: [
        {
          'subjectId': 'business',
          'subjectName': 'Business',
          'certificationLabel': 'Course Certification',
          'requiredTaskCodes': [
            'D1',
            'D2',
            'M1',
            'M2',
            'M3',
            'P1',
            'P2',
            'P3',
            'P4',
            'P5',
            'P6',
            'P7',
          ],
          'passedTaskCodes': ['P1'],
          'remainingTaskCodes': [
            'D1',
            'D2',
            'M1',
            'M2',
            'M3',
            'P2',
            'P3',
            'P4',
            'P5',
            'P6',
            'P7',
          ],
          'completionPercentage': 8,
          'averagePassedScorePercent': 80,
          'planVersion': 3,
          'planSource': 'teacher_plan',
          'planChangeReason': 'Lesson 3',
          'evidenceRows': [
            {'taskCode': 'P1', 'status': 'passed', 'bestScorePercent': 80},
            {'taskCode': 'P2', 'status': 'pending_review'},
          ],
        },
      ],
    );
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalWithDraftMissions(),
    );
    await tester.pump();
    expect(find.text('1/12 passed'), findsOneWidget);
    expect(find.text('P1 · 80%'), findsOneWidget);
    expect(find.text('P2 · Pending'), findsOneWidget);
    expect(find.text('Edit objectives'), findsOneWidget);
    expect(
      find.text(
        '8% complete · Average on passed focuses 80.0% · Plan v3 · Teacher-owned plan · Last changed Lesson 3',
      ),
      findsOneWidget,
    );
    final certification = find.byKey(const Key('teacher_certification'));
    await tester.tap(find.byKey(const Key('open_qualification_review')));
    await tester.pump();
    final review = find.byKey(const Key('teacher_qualification_review'));
    final inbox = find.byType(NotificationPanel);
    expect(tester.getSize(certification).height, lessThan(350));
    expect(tester.getSize(review).height, lessThan(150));
    expect(tester.getSize(inbox).height, lessThan(150));
    final panels = [
      tester.widget(certification),
      tester.widget(review),
      tester.widget(inbox),
    ];
    for (final width in [320.0, 390.0, 768.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: panels,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Lower panels at $width px',
      );
      expect(find.text('P1 · 80%'), findsOneWidget);
      expect(find.text('Edit objectives'), findsOneWidget);
      expect(find.text('All read'), findsOneWidget);
    }
  });

  testWidgets('compact inbox preserves notification content and tap identity', (
    tester,
  ) async {
    const notification = AppNotification(
      id: 'review-1',
      type: 'criterion_submitted',
      title: 'Review submitted Business criterion',
      message: 'Student work is ready for teacher review.',
      isRead: false,
      studentName: 'Student Alpha',
      criterionTitle: 'Business principles',
    );
    AppNotification? opened;
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: NotificationPanel(
              compact: true,
              title: 'Teacher Inbox',
              subtitle: 'Review submission alerts.',
              notifications: const [notification],
              unreadCount: 1,
              emptyMessage: 'No alerts.',
              onTapNotification: (value) => opened = value,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Student Alpha'), findsOneWidget);
    expect(find.text('Business principles'), findsOneWidget);
    await tester.tap(find.text(notification.title));
    expect(opened, same(notification));
  });

  testWidgets('top utilities open on demand and reset when switching students', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);
    final reviewAction = find.byKey(const Key('open_qualification_review'));
    final resultsAction = find.byKey(const Key('open_student_results'));
    final reviewPanel = find.byKey(const Key('teacher_qualification_review'));
    final resultsPanel = find.byKey(const Key('teacher_student_results'));
    expect(tester.widget<OutlinedButton>(reviewAction).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(resultsAction).onPressed, isNull);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalWithDraftMissions(),
    );
    await tester.pump();
    expect(reviewPanel, findsNothing);
    expect(resultsPanel, findsNothing);

    await tester.tap(reviewAction);
    await tester.pump();
    expect(reviewPanel, findsOneWidget);
    expect(
      find.text("No criteria match this teacher's subject yet."),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close Qualification Review'));
    await tester.pump();
    expect(reviewPanel, findsNothing);

    await tester.tap(resultsAction);
    await tester.pump();
    expect(resultsPanel, findsOneWidget);
    expect(find.text('Upload Result'), findsOneWidget);
    expect(find.text('Download Day'), findsOneWidget);
    expect(find.text('Result date'), findsOneWidget);
    expect(
      find.text(
        'No saved results are available yet for this student in your subjects.',
      ),
      findsOneWidget,
    );
    await tester.tap(resultsAction);
    await tester.pump();
    expect(resultsPanel, findsNothing);
    await tester.tap(resultsAction);
    await tester.tap(reviewAction);
    await tester.pump();

    await tester.tap(find.text('Switch student'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.textContaining('Student Beta').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    api.supplementalByStudent['student-b']!.complete(
      _supplementalFor('student-b', 'Beta ready'),
    );
    await tester.pump();
    expect(reviewPanel, findsNothing);
    expect(resultsPanel, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Student Results cards retain actions and adapt to the available width',
    (tester) async {
      final api = _ControlledTeacherWorkspaceApi();
      await _pumpTeacherScreen(tester, api);
      api.supplementalByStudent['student-a']!.complete(
        TeacherWorkspaceSupplementalData(
          criteria: const [],
          draftMissions: const [],
          recentMissions: const [],
          studentResults: List.generate(
            2,
            (index) => ResultHistoryItem.fromJson({
              'id': 'history-$index',
              'resultPackageId': 'result-$index',
              'missionId': 'mission-$index',
              'title': 'Assessment ${index + 1}',
              'draftFormat': 'QUESTIONS',
              'status': 'submitted',
              'sessionType': 'afternoon',
              'questionCount': 10,
              'scoreCorrect': 9,
              'scoreTotal': 10,
              'scorePercent': 90,
              'xpReward': 50,
              'xpEarned': 45,
              'taskCodes': ['P1'],
              'subject': {'id': 'business', 'name': 'Business'},
              'availableOnDate': '2026-09-21',
            }),
          ),
          notificationInbox: const NotificationInboxData(
            unreadCount: 0,
            notifications: [],
          ),
          targets: const [],
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('open_student_results')));
      await tester.pump();
      expect(find.text('Upload Result'), findsOneWidget);
      expect(find.text('Download Day'), findsOneWidget);
      expect(find.text('View Result'), findsNWidgets(2));
      expect(find.text('Download Result'), findsNWidgets(2));
      expect(find.text('9/10 (90%) score · 45/50 XP'), findsNWidgets(2));
      expect(find.text('Task Focus: P1'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Assessment 1')).dy,
        tester.getTopLeft(find.text('Assessment 2')).dy,
      );
      expect(
        tester.getTopLeft(find.text('Assessment 2')).dx,
        greaterThan(tester.getTopLeft(find.text('Assessment 1')).dx),
      );
      // Exercise the result panel independently of the timetable and assigned
      // mission headers, which have their own responsive-layout coverage.
      final resultsPanel = tester.widget(
        find.byKey(const Key('teacher_student_results')),
      );
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: resultsPanel,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Assessment 2')).dy,
        greaterThan(tester.getTopLeft(find.text('Assessment 1')).dy),
      );
      expect(find.text('View Result'), findsNWidgets(2));
      expect(find.text('Download Result'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Student Results combines subject, date, task and A/B filters', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);
    ResultHistoryItem result(
      String id,
      String subject,
      String code,
      String date,
      String sequence,
    ) => ResultHistoryItem.fromJson({
      'resultPackageId': id,
      'missionId': 'mission-$id',
      'title': 'Saved $id',
      'draftFormat': 'QUESTIONS',
      'taskCodes': [code],
      'questionCount': 10,
      'assessmentSequenceByTaskCode': {code: sequence},
      'subject': {'id': subject, 'name': subject},
      'availableOnDate': date,
    });
    api.supplementalByStudent['student-a']!.complete(
      TeacherWorkspaceSupplementalData(
        criteria: const [],
        draftMissions: const [],
        recentMissions: const [],
        targets: const [],
        notificationInbox: const NotificationInboxData(
          unreadCount: 0,
          notifications: [],
        ),
        studentResults: [
          result('business-a', 'Business', 'P1', '2026-11-18', 'A'),
          result('business-b', 'Business', 'P1', '2026-11-18', 'B'),
          result('business-old', 'Business', 'P1', '2026-11-17', 'B'),
          result('business-p2', 'Business', 'P2', '2026-11-18', 'B'),
          result('sport-b', 'Sport', 'P1', '2026-11-18', 'B'),
        ],
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('open_student_results')));
    await tester.pump();
    final panel = find.byKey(const Key('teacher_student_results'));
    final subject = find
        .descendant(of: panel, matching: find.text('Business'))
        .first;
    await tester.ensureVisible(subject);
    await tester.tap(subject);
    await tester.pump();
    final date = find.descendant(
      of: panel,
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    await tester.tap(find.text('18/11/2026').last);
    await tester.pumpAndSettle();
    for (final key in [
      'result_task_filter_p1',
      'result_type_filter_assessmentB',
    ]) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
    }
    expect(find.text('Saved business-b'), findsOneWidget);
    for (final id in ['business-a', 'business-old', 'business-p2', 'sport-b']) {
      expect(find.text('Saved $id'), findsNothing);
    }
    expect(find.text('View Result'), findsOneWidget);
    expect(find.text('Download Result'), findsOneWidget);
    expect(find.text('1 saved result'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Draft Missions filters by task focus without changing data', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.complete(
      _supplementalWithDraftMissions(),
    );
    await tester.pump();

    expect(find.byKey(const Key('draft_level_filter_all')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_p1')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_p2')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_p3')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_p4')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_m1')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_m2')), findsOneWidget);
    expect(find.byKey(const Key('draft_level_filter_m3')), findsOneWidget);
    expect(find.byKey(const Key('draft_filter_all')), findsOneWidget);
    expect(find.byKey(const Key('draft_filter_objective')), findsOneWidget);
    expect(find.byKey(const Key('draft_filter_theory')), findsOneWidget);
    expect(find.byKey(const Key('draft_filter_essay')), findsOneWidget);
    expect(find.byKey(const Key('draft_filter_assessmentA')), findsOneWidget);
    expect(find.text('P1 Draft'), findsOneWidget);
    expect(find.text('P2 Draft'), findsOneWidget);
    expect(find.text('M1 Draft'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('draft_level_filter_p2')));
    await tester.tap(find.byKey(const Key('draft_level_filter_p2')));
    await tester.pump();

    expect(find.text('P1 Draft'), findsNothing);
    expect(find.text('P2 Draft'), findsOneWidget);
    expect(find.text('M1 Draft'), findsNothing);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('draft_level_filter_all')));
    await tester.tap(find.byKey(const Key('draft_filter_theory')));
    await tester.pump();

    expect(find.text('P1 Draft'), findsNothing);
    expect(find.text('P2 Draft'), findsNothing);
    expect(find.text('M1 Draft'), findsOneWidget);
  });

  testWidgets('late old-student data cannot overwrite a new selection', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);

    await tester.tap(find.text('Switch student'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.textContaining('Student Beta').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Student Beta'), findsOneWidget);
    expect(find.text('Year 11 · 20 XP'), findsOneWidget);
    api.supplementalByStudent['student-b']!.complete(
      _supplementalFor('student-b', 'Beta review ready'),
    );
    await tester.pump();
    expect(find.text('Beta review ready'), findsWidgets);

    api.supplementalByStudent['student-a']!.complete(
      _supplementalFor('student-a', 'Stale Alpha review'),
    );
    await tester.pump();

    expect(find.text('Beta review ready'), findsWidgets);
    expect(find.text('Stale Alpha review'), findsNothing);
  });

  testWidgets('supplemental failure keeps the core workspace usable', (
    tester,
  ) async {
    final api = _ControlledTeacherWorkspaceApi();
    await _pumpTeacherScreen(tester, api);
    api.supplementalByStudent['student-a']!.completeError(
      const FocusMissionApiException('Synthetic secondary failure.'),
    );
    await tester.pump();

    expect(find.text('Student Alpha'), findsOneWidget);
    expect(find.text('Year 10 · 10 XP'), findsOneWidget);
    expect(find.text('Switch student'), findsOneWidget);
    expect(
      find.text(
        'The core workspace is ready. Some supporting panels could not load.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });
}
