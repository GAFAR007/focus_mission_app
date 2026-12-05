/**
 * WHAT: Checks the compact management dashboard and access to existing tools.
 * WHY: Summaries must remain readable across screen sizes without hiding data
 * or losing access to targets, results, and student controls.
 * HOW: Pump the real screen with synthetic API responses at desktop and mobile
 * sizes, then open the existing detail views from the summary actions.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/management/presentation/management_overview_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

const _session = AuthSession(
  token: 'synthetic-token',
  user: AppUser(id: 'management', name: 'Management', role: 'management'),
);
const _student = StudentSummary(
  id: 'student',
  name: 'Synthetic Learner',
  yearGroup: 'Year 11',
  xp: 130,
  streak: 3,
);

class _DashboardApi extends FocusMissionApi {
  final bool empty;
  List<ResultHistoryItem>? resultHistory;
  String? savedYearGroup;
  String? savedStudentId;
  String? markedNotificationId;
  bool withNotification = false;
  bool withSecondStudent = false;
  _DashboardApi({this.empty = false});

  bool calendarMissing = false;
  bool calendarConflict = false;
  int calendarSaves = 0;
  int calendarLoads = 0;
  int calendarRevision = 3;
  List<SchoolHalfTerm>? savedCalendarTerms;
  String get calendarYear {
    final now = DateTime.now();
    final start = now.month >= 9 ? now.year : now.year - 1;
    return '$start-${start + 1}';
  }

  List<SchoolReportingCalendar> calendarPayload() {
    final start = int.parse(calendarYear.substring(0, 4));
    return [
      SchoolReportingCalendar(
        academicYear: calendarYear,
        revision: calendarRevision,
        halfTerms:
            savedCalendarTerms ??
            [
              for (final pair in <(String, String, String)>[
                ('Autumn 1', '$start-09-01', '$start-10-23'),
                ('Autumn 2', '$start-11-02', '$start-12-18'),
                ('Spring 1', '${start + 1}-01-04', '${start + 1}-02-12'),
                ('Spring 2', '${start + 1}-02-22', '${start + 1}-03-26'),
                ('Summer 1', '${start + 1}-04-12', '${start + 1}-05-28'),
                ('Summer 2', '${start + 1}-06-07', '${start + 1}-07-23'),
              ])
                SchoolHalfTerm(
                  name: pair.$1,
                  startDate: pair.$2,
                  endDate: pair.$3,
                ),
            ],
      ),
    ];
  }

  @override
  Future<List<SchoolReportingCalendar>> fetchSchoolReportingCalendars({
    required String token,
  }) async {
    calendarLoads++;
    return calendarMissing ? [] : calendarPayload();
  }

  @override
  Future<List<SchoolReportingCalendar>> saveSchoolReportingCalendar({
    required String token,
    required String academicYear,
    required int expectedRevision,
    required List<SchoolHalfTerm> halfTerms,
  }) async {
    expect(token, _session.token);
    expect(academicYear, calendarYear);
    expect(expectedRevision, calendarRevision);
    expect(halfTerms.length, 6);
    calendarSaves++;
    if (calendarConflict) {
      throw const FocusMissionApiException(
        'School dates changed. Reload the calendar and try again.',
      );
    }
    calendarRevision++;
    calendarMissing = false;
    savedCalendarTerms = halfTerms.toList();
    return calendarPayload();
  }

  @override
  Future<MentorWorkspaceData> loadMentorWorkspace({
    required AuthSession mentorSession,
    String? selectedStudentId,
    String dateKey = '',
  }) async => MentorWorkspaceData(
    session: _session,
    students: [
      _student,
      if (withSecondStudent)
        const StudentSummary(
          id: 'student-2',
          name: 'Another Learner',
          yearGroup: 'Year 10',
          xp: 0,
          streak: 0,
        ),
    ],
    selectedStudent: _student,
    overview: MentorOverviewData.fromJson({
      'student': {'id': _student.id, 'name': _student.name},
      'metrics': {'weeklyXp': 70, 'completedMissions': 36},
    }),
    timetable: const [],
    notificationInbox: NotificationInboxData(
      unreadCount: withNotification ? 1 : 0,
      notifications: withNotification
          ? [
              AppNotification(
                id: 'alert',
                type: 'learning_review_required',
                title: 'Review learning check',
                message: 'A learner needs review.',
                isRead: false,
              ),
            ]
          : [],
    ),
  );

  @override
  Future<AppUser> updateManagementStudentYearGroup({
    required String token,
    required String studentId,
    required String yearGroup,
  }) async {
    expect(token, _session.token);
    savedStudentId = studentId;
    savedYearGroup = yearGroup;
    return AppUser(
      id: studentId,
      name: _student.name,
      role: 'student',
      yearGroup: yearGroup,
    );
  }

  @override
  Future<AppNotification> markNotificationRead({
    required String token,
    required String notificationId,
  }) async {
    expect(token, _session.token);
    markedNotificationId = notificationId;
    return AppNotification(
      id: notificationId,
      type: 'learning_review_required',
      title: 'Review learning check',
      message: 'A learner needs review.',
      isRead: true,
    );
  }

  @override
  Future<List<ResultHistoryItem>> fetchManagementStudentResults({
    required String token,
    required String studentId,
  }) async =>
      resultHistory ??
      (empty
          ? []
          : [
              ResultHistoryItem.fromJson({
                'id': 'result',
                'title': 'Saved result example',
                'createdAt': '2026-09-25T12:00:00Z',
                'subject': {'id': 'business', 'name': 'Business'},
              }),
            ]);

  @override
  Future<ManagementTargetHistory> fetchManagementStudentTargets({
    required String token,
    required String studentId,
    required String dateKey,
  }) async {
    final now = DateTime.now();
    var weekday = DateTime(now.year, now.month, 1);
    while (weekday.weekday > DateTime.friday) {
      weekday = weekday.add(const Duration(days: 1));
    }
    final date =
        '${weekday.year}-${weekday.month.toString().padLeft(2, '0')}-${weekday.day.toString().padLeft(2, '0')}';
    return ManagementTargetHistory.fromJson({
      'targets': empty
          ? []
          : [
              {
                'id': 'target',
                'title': 'Finish one daily mission',
                'status': 'pending',
                'difficulty': 'medium',
                'awardDateKey': date,
                'xpAwarded': 0,
              },
            ],
    });
  }

  @override
  Future<List<SubjectCertificationSummary>>
  fetchManagementStudentCertification({
    required String token,
    required String studentId,
  }) async => empty
      ? []
      : [
          SubjectCertificationSummary.fromJson({
            'subjectId': 'business',
            'subjectName': 'Business',
            'requiredTaskCodes': ['P1', 'P2'],
            'passedTaskCodes': ['P1'],
          }),
        ];
  @override
  Future<List<SubjectCertificationSettings>>
  fetchManagementCertificationSubjects({required String token}) async => [];
  @override
  Future<List<TeacherSummary>> fetchManagementTeachers({
    required String token,
  }) async => [];
  @override
  Future<List<StudentSummary>> fetchManagementStudents({
    required String token,
    String status = 'active',
  }) async => [];
}

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  bool empty = false,
  _DashboardApi? api,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1100);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: ManagementOverviewScreen(
        session: _session,
        api: api ?? _DashboardApi(empty: empty),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1440.0]) {
    testWidgets('management configures all six school half-terms at $width', (
      tester,
    ) async {
      final api = _DashboardApi();
      await _pump(tester, width: width, api: api);
      final open = find.byKey(const Key('school_half_term_dates'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(api.calendarLoads, 1);
      final dialog = find.byType(AlertDialog);
      final content = tester.widget<AlertDialog>(dialog).content!;
      // WHY: Every period is present even when the dialog scrolls on phones.
      for (final name in [
        'Autumn 1',
        'Autumn 2',
        'Spring 1',
        'Spring 2',
        'Summer 1',
        'Summer 2',
      ]) {
        expect(
          find.descendant(of: dialog, matching: find.text(name)),
          findsOneWidget,
        );
      }
      expect(content, isA<SizedBox>());
      api.calendarConflict = true;
      await tester.tap(find.byKey(const Key('save_school_calendar')));
      await tester.pumpAndSettle();
      expect(api.calendarSaves, 1);
      expect(
        find.text('School dates changed. Reload the calendar and try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();
      expect(api.calendarLoads, 2);
      api.calendarConflict = false;
      await tester.tap(find.byKey(const Key('save_school_calendar')));
      await tester.pumpAndSettle();
      expect(api.calendarRevision, 4);
      expect(api.calendarSaves, 2);
      expect(find.text('School half-term dates saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('management opens backend defaults and saves an override once', (
    tester,
  ) async {
    final api = _DashboardApi()..calendarRevision = 0;
    await _pump(tester, width: 1000, api: api);
    final open = find.byKey(const Key('school_half_term_dates'));
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(
      find.text('England default · teaching plans and Essex calendar'),
      findsOneWidget,
    );
    expect(find.text('Set start and end dates'), findsNothing);
    expect(api.calendarSaves, 0);
    await tester.tap(find.byKey(const Key('save_school_calendar')));
    await tester.pumpAndSettle();
    expect(api.calendarSaves, 1);
    expect(api.calendarRevision, 1);
    expect(find.text('School dates saved by management'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'missing school calendar stays blank and cannot save incomplete dates',
    (tester) async {
      final api = _DashboardApi()
        ..calendarMissing = true
        ..calendarRevision = 0;
      await _pump(tester, width: 1000, api: api);
      final open = find.byKey(const Key('school_half_term_dates'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Set start and end dates'), findsNWidgets(6));
      expect(find.text('Save all term dates'), findsOneWidget);
      await tester.tap(find.byKey(const Key('save_school_calendar')));
      await tester.pumpAndSettle();
      expect(
        find.text('Set start and end dates for all six half-terms.'),
        findsOneWidget,
      );
      expect(api.calendarSaves, 0);
      await tester.tap(find.byKey(const ValueKey('school_term_0_range')));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.byTooltip('Switch to input'));
      await tester.pumpAndSettle();
      final year = api.calendarYear.substring(0, 4);
      final fields = find.descendant(
        of: find.byType(DateRangePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '01/09/$year');
      await tester.enterText(fields.at(1), '23/10/$year');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('01/09/$year – 23/10/$year'), findsOneWidget);
      expect(find.text('Set start and end dates'), findsNWidgets(5));
      expect(
        api.calendarSaves,
        0,
        reason: 'Choosing a range does not auto-save school dates',
      );
      await tester.tap(find.byKey(const Key('save_school_calendar')));
      await tester.pumpAndSettle();
      expect(
        api.calendarSaves,
        0,
        reason: 'All six ranges must be supplied before saving',
      );
      final remaining = api.calendarPayload().single.halfTerms;
      for (var index = 1; index < remaining.length; index++) {
        final range = find.byKey(ValueKey('school_term_${index}_range'));
        await tester.ensureVisible(range);
        await tester.tap(range);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Switch to input'));
        await tester.pumpAndSettle();
        final inputs = find.descendant(
          of: find.byType(DateRangePickerDialog),
          matching: find.byType(TextField),
        );
        String input(String date) =>
            '${date.substring(8, 10)}/${date.substring(5, 7)}/${date.substring(0, 4)}';
        await tester.enterText(inputs.at(0), input(remaining[index].startDate));
        await tester.enterText(inputs.at(1), input(remaining[index].endDate));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      expect(api.calendarSaves, 0);
      await tester.tap(find.byKey(const Key('save_school_calendar')));
      await tester.pumpAndSettle();
      expect(api.calendarSaves, 1);
      expect(api.savedCalendarTerms!.length, 6);
      expect(api.savedCalendarTerms!.first.startDate, '$year-09-01');
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        find.text('01/09/$year – 23/10/$year'),
        findsOneWidget,
        reason: 'Saved once and reused when the calendar is opened again',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'management results combine existing subject/date with task/type',
    (tester) async {
      final api = _DashboardApi();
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
      api.resultHistory = [
        result('business-a', 'Business', 'P1', '2026-11-18', 'A'),
        result('business-b', 'Business', 'P1', '2026-11-18', 'B'),
        result('older-b', 'Business', 'P1', '2026-11-17', 'B'),
        result('p2-b', 'Business', 'P2', '2026-11-18', 'B'),
        result('sport-b', 'Sport', 'P1', '2026-11-18', 'B'),
      ];
      await _pump(tester, width: 1440, api: api);
      final open = find.byKey(const Key('management_view_results'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final bar = find.byKey(const Key('result_task_filter_p1'));
      final subject = find.widgetWithText(InkWell, 'Business').last;
      await tester.ensureVisible(subject);
      await tester.tap(subject);
      await tester.pumpAndSettle();
      final date = find.byType(DropdownButtonFormField<String>).last;
      await tester.ensureVisible(date);
      await tester.tap(date);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-18').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(bar);
      await tester.tap(bar);
      await tester.pumpAndSettle();
      final type = find.byKey(const Key('result_type_filter_assessmentB'));
      await tester.ensureVisible(type);
      await tester.tap(type);
      await tester.pumpAndSettle();
      expect(find.text('Saved business-b'), findsOneWidget);
      for (final id in ['business-a', 'older-b', 'p2-b', 'sport-b']) {
        expect(find.text('Saved $id'), findsNothing);
      }
      expect(find.text('1 saved result'), findsOneWidget);
      expect(find.text('Download filtered results'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'desktop shows two-column summaries before opening detail tools',
    (tester) async {
      await _pump(tester, width: 1440);
      expect(tester.takeException(), isNull);
      expect(find.text('1 total'), findsOneWidget);
      expect(find.text('1 pending'), findsOneWidget);
      expect(find.text('0 XP'), findsOneWidget);
      expect(find.text('1/2 passed'), findsNWidgets(2));
      expect(find.text('1 saved results'), findsOneWidget);
      expect(find.text('Download target results'), findsNothing);
      expect(find.text('Download filtered results'), findsNothing);
      expect(find.text('Archive student'), findsOneWidget);
      final details = tester.getTopLeft(find.text('Student details'));
      final snapshot = tester.getTopLeft(find.text('Delivery Snapshot'));
      expect(snapshot.dy, details.dy);
      expect(snapshot.dx, greaterThan(details.dx));

      await tester.tap(find.byKey(const Key('management_view_targets')));
      await tester.pumpAndSettle();
      expect(find.text('Target date'), findsOneWidget);
      expect(find.text('Download target results'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(
        find.byKey(const Key('management_view_results')),
      );
      await tester.tap(find.byKey(const Key('management_view_results')));
      await tester.pumpAndSettle();
      expect(find.text('Result date'), findsOneWidget);
      expect(find.text('Download filtered results'), findsOneWidget);
      expect(find.text('Saved result example'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 768.0]) {
    testWidgets('summaries stack without overflow at width $width', (
      tester,
    ) async {
      await _pump(tester, width: width);
      expect(tester.takeException(), isNull);
      final details = tester.getTopLeft(find.text('Student details'));
      final snapshot = tester.getTopLeft(find.text('Delivery Snapshot'));
      expect(snapshot.dx, details.dx);
      expect(snapshot.dy, greaterThan(details.dy));
      expect(find.text('Switch student'), findsOneWidget);
      expect(find.text('View archived'), findsOneWidget);
    });
  }

  testWidgets(
    'empty summaries offer existing tools without invented workflows',
    (tester) async {
      await _pump(tester, width: 1440, empty: true);
      expect(find.text('No targets recorded for this month.'), findsOneWidget);
      expect(
        find.text('No certification progress recorded yet.'),
        findsOneWidget,
      );
      expect(find.text('0 saved results'), findsOneWidget);
      expect(find.text('No management notifications yet.'), findsOneWidget);
      expect(find.text('View results & downloads'), findsOneWidget);
      expect(find.text('Upload result'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('year group edits save through the existing management API', (
    tester,
  ) async {
    final api = _DashboardApi();
    await _pump(tester, width: 1440, api: api);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year 10').last);
    await tester.pumpAndSettle();
    expect(api.savedYearGroup, isNull);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.savedYearGroup, 'Year 10');
    expect(api.savedStudentId, 'student');
    expect(tester.takeException(), isNull);
  });

  testWidgets('certification and administrative forms remain reachable', (
    tester,
  ) async {
    await _pump(tester, width: 1440);
    for (final entry in {
      'View evidence': 'Task-focus certification',
      'Certification setup': 'Certification Setup',
      'Create account': 'Add New Student',
      'Teacher subjects': 'Teacher Subject Setup',
    }.entries) {
      await tester.ensureVisible(find.text(entry.key));
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('inbox uses the existing mark-read handler', (tester) async {
    final api = _DashboardApi()..withNotification = true;
    await _pump(tester, width: 1440, api: api);
    await tester.ensureVisible(find.text('Open inbox'));
    await tester.tap(find.text('Open inbox'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Review learning check').last);
    await tester.tap(find.text('Review learning check').last);
    await tester.pumpAndSettle();
    expect(api.markedNotificationId, 'alert');
    expect(find.text('0 unread'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'student picker and archive confirmation preserve their workflows',
    (tester) async {
      await _pump(
        tester,
        width: 1440,
        api: _DashboardApi()..withSecondStudent = true,
      );
      await tester.tap(find.text('Switch student'));
      await tester.pumpAndSettle();
      expect(find.byType(ManagementStudentPickerSheet), findsOneWidget);
      await tester.tap(find.text('Synthetic Learner').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive student'));
      await tester.pumpAndSettle();
      expect(find.text('Archive student?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Archive student?'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('last active learner still cannot be archived', (tester) async {
    await _pump(tester, width: 1440);
    await tester.tap(find.text('Archive student'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Add another active student before archiving the final learner.',
      ),
      findsOneWidget,
    );
    expect(find.text('Archive student?'), findsNothing);
  });
}
