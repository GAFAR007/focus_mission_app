/**
 * WHAT:
 * Tests the teacher report's editable learning objective, copyable evidence,
 * separate Student/Teacher exports, compact server-owned calculation rendering,
 * and persisted report payload.
 * WHY:
 * Pending evidence must never appear as a fake final score, and report wording
 * must remain separate from immutable student evidence.
 * HOW:
 * Render a mocked report response, edit report wording, save it, and inspect the
 * PUT without mutating submitted evidence.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/teacher/presentation/criterion_draft_report_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> navigationJson() => {
  'subject': {'id': 'subject-id', 'name': 'Business'},
  'units': [
    {
      'id': 'unit-11',
      'title': 'Unit 11',
      'workCount': 2,
      'criteria': [
        {
          'code': 'P1',
          'group': 'Pass',
          'description': 'Explain how a business operates online.',
        },
      ],
    },
  ],
};

Map<String, dynamic> reportJson({
  String essayComment = 'Original feedback',
  bool includeReferenceMissions = false,
}) {
  return {
    'title': 'Business – Unit 11',
    'subject': {'id': 'subject-id', 'name': 'Business'},
    'unit': {'id': 'unit-11', 'title': 'Unit 11'},
    'hasSubmittedEvidence': true,
    'taskCode': 'P1',
    'criterionWording': 'Explain how a business operates online.',
    'criterionWordingAvailable': true,
    'q5': {
      'label': 'Q5 Daily',
      'status': 'scored',
      'resultPackageId': 'q5-result',
      'correct': 5,
      'total': 5,
      'percent': 100,
      'passed': true,
    },
    'q8': {
      'label': 'Q8 Revision',
      'status': 'scored',
      'resultPackageId': 'q8-result',
      'correct': 8,
      'total': 8,
      'percent': 100,
      'passed': true,
    },
    'essay': {
      'status': 'scored',
      'resultPackageId': 'essay-result',
      if (includeReferenceMissions) 'missionId': 'essay-mission',
      'question': 'Explain how online businesses reach customers.',
      'finalEssayText': 'Exact student essay wording.',
      'scoreCorrect': 19,
      'scoreTotal': 30,
      'percent': 63,
      'teacherComment': essayComment,
      'nextTime': 'Develop the conclusion.',
      'history': {
        'kind': 'move',
        'title': 'Moved from P1 to P2',
        'detail': 'Moved by Teacher',
        'at': '2026-09-23T10:00:00.000Z',
      },
    },
    'theory': {
      'status': 'scored',
      'resultPackageId': 'theory-result',
      if (includeReferenceMissions) 'missionId': 'theory-mission',
      'percent': 71,
      'passed': true,
      'history': {
        'kind': 'redo',
        'title': 'Redo attempt',
        'detail': 'Previous result: 68.8% · Current: Pending',
        'at': '2026-09-23T10:00:00.000Z',
      },
      'questions': [
        {
          'questionIndex': 0,
          'prompt': 'What is an online business?',
          'studentAnswer': 'Exact theory answer.',
          'originalTeacherScore': 71,
          'teacherComment': 'Clear answer.',
          'evidenceFiles': [
            {
              'id': 'evidence-1',
              'originalFileName': 'theory-evidence.docx',
              'detectedType': 'docx',
              'fileSize': 2048,
              'parsedType': 'blocks',
              'previewStatus': 'available',
              'extractedContent': {
                'blocks': [
                  {'type': 'paragraph', 'text': 'Structured draft evidence.'},
                ],
              },
              'questionIndex': 0,
              'status': 'submitted',
            },
          ],
        },
      ],
    },
    'assessmentA': {
      'label': 'P1 Assessment A',
      'status': 'pending',
      'resultPackageId': '',
    },
    'assessmentB': {
      'label': 'P1 Assessment B',
      'status': 'not_created',
      'resultPackageId': '',
    },
    'calculation': {
      'status': 'pending',
      'overallPercent': null,
      'securedContribution': 47.45,
      'rows': [
        {
          'key': 'theory',
          'label': 'Theory',
          'weightPercent': 35,
          'percent': 71,
          'contribution': 24.85,
          'status': 'scored',
        },
        {
          'key': 'assessmentA',
          'label': 'Assessment A',
          'weightPercent': 35,
          'percent': null,
          'contribution': null,
          'status': 'pending',
        },
        {
          'key': 'essay',
          'label': 'Essay Builder - Final Essay',
          'weightPercent': 20,
          'percent': 63,
          'contribution': 12.6,
          'status': 'scored',
        },
        {
          'key': 'q5',
          'label': 'Q5 Daily',
          'weightPercent': 5,
          'percent': 100,
          'contribution': 5,
          'status': 'scored',
        },
        {
          'key': 'q8',
          'label': 'Q8 Revision',
          'weightPercent': 5,
          'percent': 100,
          'contribution': 5,
          'status': 'scored',
        },
      ],
    },
    'criterionStatus': {
      'status': 'not_passed',
      'passed': false,
      'reason': 'Assessment A is pending.',
    },
  };
}

void main() {
  testWidgets('renders selectable evidence and keeps overall score Pending', (
    tester,
  ) async {
    Map<String, dynamic>? savedBody;
    final requestedCopies = <String>[];
    final requestedEditableCopies = <Uri>[];
    final requestedReferencePaths = <String>[];
    final api = FocusMissionApi(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/references')) {
          requestedReferencePaths.add(request.url.path);
          return http.Response(
            jsonEncode({'references': [], 'editable': true}),
            200,
          );
        }
        if (request.url.path.endsWith('/report-navigation')) {
          return http.Response(jsonEncode(navigationJson()), 200);
        }
        if (request.url.path.endsWith('/student-copy.pptx')) {
          requestedEditableCopies.add(request.url);
          return http.Response.bytes(
            [0x50, 0x4b, 3, 4],
            200,
            headers: {
              'content-type':
                  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            },
          );
        }
        if (request.url.path.endsWith('/draft-report.pdf')) {
          requestedCopies.add(request.url.queryParameters['copy'] ?? '');
          return http.Response.bytes(
            const [37, 80, 68, 70],
            200,
            headers: const {'content-type': 'application/pdf'},
          );
        }
        if (request.method == 'PUT') {
          savedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'report': reportJson(
                essayComment: 'Edited comment',
                includeReferenceMissions: true,
              ),
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'report': reportJson(includeReferenceMissions: true)}),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );

    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: CriterionDraftReportScreen(
          session: const AuthSession(
            token: 'teacher-token',
            user: AppUser(id: 'teacher-id', name: 'Teacher', role: 'teacher'),
          ),
          student: const StudentSummary(
            id: 'student-id',
            name: 'Sudais Dahir',
            xp: 0,
            streak: 0,
          ),
          subjectId: 'subject-id',
          taskCode: 'P1',
          missions: const [],
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      requestedReferencePaths,
      contains('/api/teacher/missions/essay-mission/questions/0/references'),
    );
    expect(
      requestedReferencePaths,
      contains('/api/teacher/missions/theory-mission/questions/0/references'),
    );
    expect(
      find.widgetWithText(SelectableText, 'Exact student essay wording.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Exact theory answer.'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.widgetWithText(SelectableText, 'Exact theory answer.'),
      findsOneWidget,
    );
    expect(find.text('theory-evidence.docx'), findsOneWidget);
    expect(find.byKey(const Key('evidence_history_move')), findsOneWidget);
    expect(find.byKey(const Key('evidence_history_redo')), findsOneWidget);
    final criterionWording = find.byKey(const Key('criterion_wording_field'));
    await tester.scrollUntilVisible(
      criterionWording,
      -400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(criterionWording, findsOneWidget);
    await tester.enterText(criterionWording, 'Updated P1 learning objective.');
    final comment = find.byKey(const Key('essay_report_comment'));
    await tester.ensureVisible(comment);
    await tester.enterText(comment, 'Edited comment');

    await tester.scrollUntilVisible(
      find.byKey(const Key('criterion_report_overall_score')),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const Key('criterion_report_overall_score')),
      findsOneWidget,
    );
    expect(find.text('Pending'), findsWidgets);
    expect(find.text('47.45 / 100'), findsOneWidget);
    expect(
      find.byKey(const Key('criterion_report_secured_progress')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('criterion_calculation_theory')),
      findsOneWidget,
    );
    expect(find.text('P1 Overall Scoring Structure'), findsNothing);

    final saveButton = find.text('Save report updates');
    await tester.scrollUntilVisible(
      saveButton,
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(savedBody?['criterionWording'], 'Updated P1 learning objective.');
    expect(savedBody?['essayTeacherComment'], 'Edited comment');
    expect(savedBody?['theoryQuestionComments'], isA<List<dynamic>>());
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    for (final key in const [
      Key('download_editable_student_copy'),
      Key('export_student_report_copy'),
      Key('export_teacher_report_copy'),
    ]) {
      await tester.scrollUntilVisible(
        find.byKey(key),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }
    expect(requestedCopies, ['student', 'teacher']);
    expect(
      requestedEditableCopies.single.path,
      contains('/task-focus/P1/student-copy.pptx'),
    );
    expect(requestedEditableCopies.single.queryParameters['unitId'], 'unit-11');
    expect(find.text('Draft Report PDF downloaded.'), findsNothing);
  });

  testWidgets('refresh rebuilds the live total after marking changes', (
    tester,
  ) async {
    var reportReads = 0;
    final api = FocusMissionApi(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/references')) {
          return http.Response(
            jsonEncode({'references': [], 'editable': true}),
            200,
          );
        }
        if (request.url.path.endsWith('/report-navigation')) {
          return http.Response(jsonEncode(navigationJson()), 200);
        }
        reportReads += 1;
        final response = reportJson();
        if (reportReads > 1) {
          response['assessmentA'] = {
            'label': 'P1 Assessment A',
            'status': 'scored',
            'resultPackageId': 'assessment-result',
            'correct': 10,
            'total': 10,
            'percent': 100,
            'passed': true,
          };
          response['calculation'] = {
            'status': 'scored',
            'overallPercent': 82.45,
            'securedContribution': 82.45,
            'rows': [
              {
                'key': 'theory',
                'label': 'Theory',
                'weightPercent': 35,
                'percent': 71,
                'contribution': 24.85,
                'status': 'scored',
              },
              {
                'key': 'assessmentA',
                'label': 'Assessment A',
                'weightPercent': 35,
                'percent': 100,
                'contribution': 35,
                'status': 'scored',
              },
              {
                'key': 'essay',
                'label': 'Essay Builder - Final Essay',
                'weightPercent': 20,
                'percent': 63,
                'contribution': 12.6,
                'status': 'scored',
              },
              {
                'key': 'q5',
                'label': 'Q5 Daily',
                'weightPercent': 5,
                'percent': 100,
                'contribution': 5,
                'status': 'scored',
              },
              {
                'key': 'q8',
                'label': 'Q8 Revision',
                'weightPercent': 5,
                'percent': 100,
                'contribution': 5,
                'status': 'scored',
              },
            ],
          };
        }
        return http.Response(
          jsonEncode({'report': response}),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: CriterionDraftReportScreen(
          session: const AuthSession(
            token: 'teacher-token',
            user: AppUser(id: 'teacher-id', name: 'Teacher', role: 'teacher'),
          ),
          student: const StudentSummary(
            id: 'student-id',
            name: 'Sudais Dahir',
            xp: 0,
            streak: 0,
          ),
          subjectId: 'subject-id',
          taskCode: 'P1',
          missions: const [],
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('criterion_report_overall_score')),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Pending'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Refresh report'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('criterion_report_overall_score')),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('82.45%'), findsOneWidget);
    expect(
      find.byKey(const Key('criterion_calculation_assessmentA')),
      findsOneWidget,
    );
    expect(reportReads, 2);
    expect(tester.takeException(), isNull);
  });
}
