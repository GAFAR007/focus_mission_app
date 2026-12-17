/**
 * WHAT: Exercises teacher Test and Exam browsing, preview, and publishing.
 * WHY: A teacher must open the right learner's saved questions and retain the
 * existing publishing checks while combining subject, type, and status filters.
 * HOW: Pump the real library and editor using a synthetic, recording API.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/teacher/models/standalone_paper_models.dart';
import 'package:focus_mission_app/features/teacher/presentation/standalone_paper_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

const _session = AuthSession(
  token: 'synthetic-token',
  user: AppUser(id: 'teacher', name: 'Teacher', role: 'teacher'),
);
const _student = StudentSummary(
  id: 'learner',
  name: 'Learner Alpha',
  xp: 0,
  streak: 0,
);

StandalonePaperDraft _paper(
  String id,
  String title,
  String kind,
  String status, {
  String subject = 'Business',
}) => StandalonePaperDraft.fromJson({
  'id': id,
  'teacherId': 'teacher',
  'studentId': 'learner',
  'title': title,
  'paperKind': kind,
  'status': status,
  'targetDate': '2026-11-19',
  'sessionType': 'morning',
  'durationMinutes': kind == 'EXAM' ? 30 : 0,
  'subject': {'id': subject.toLowerCase(), 'name': subject},
  'sourceUnitText': 'Read this learning passage.',
  'itemCount': 3,
  'items': [
    {
      'itemType': 'OBJECTIVE',
      'learningText': 'Learn about working links.',
      'prompt': 'Which link works?',
      'options': ['Alpha', 'Beta', 'Gamma', 'Delta'],
      'correctIndex': 1,
      'explanation': 'Beta matches the file.',
    },
    {
      'itemType': 'FILL_GAP',
      'prompt': 'The Home page is _____.',
      'expectedAnswer': 'index.html',
      'acceptedAnswers': ['index.html'],
    },
    {
      'itemType': 'THEORY',
      'prompt': 'Explain how to test the link.',
      'expectedAnswer': 'Save and click the link.',
      'minWordCount': 30,
      'explanation': 'Credit a browser check.',
    },
  ],
});

class _PaperApi extends FocusMissionApi {
  @override
  Future<List<StandalonePaperDraft>> fetchReusableStandalonePapers({
    required String token,
    required String studentId,
  }) async => [];
  @override
  Future<List<ReportUnitOption>> fetchStandalonePaperUnits({
    required String token,
    required String studentId,
    required String subjectId,
  }) async => [];
  List<StandalonePaperDraft> papers = [
    _paper('test-draft', 'Business draft', 'TEST', 'draft'),
    _paper('test-live', 'Business published', 'TEST', 'published'),
    _paper('exam-draft', 'Sport draft', 'EXAM', 'draft', subject: 'Sport'),
    _paper(
      'exam-live',
      'Sport published',
      'EXAM',
      'published',
      subject: 'Sport',
    ),
  ];
  final requests = <String>[];
  final publishedIds = <String>[];
  final reinstatedIds = <String>[];
  @override
  Future<void> reinstateStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    reinstatedIds.add(paperId);
  }

  String? sittingStatus;
  String? mismatchedPaper;
  final downloads = <String>[];
  @override
  Future<List<int>> downloadStandaloneStudentResult({
    required String token,
    required String studentId,
    required String paperId,
    required String sessionId,
    bool progress = false,
    bool blank = false,
  }) async {
    downloads.add('$studentId:$paperId:$sessionId:$progress:$blank');
    throw Exception('Synthetic download captured');
  }

  bool failLoad = false;
  bool rejectPublish = false;

  @override
  Future<List<StandalonePaperDraft>> fetchStandalonePapers({
    required String token,
    required String studentId,
    required String paperKind,
  }) async {
    requests.add('$studentId:$paperKind');
    if (failLoad) throw Exception('Could not load saved papers');
    return papers
        .where((p) => paperKind.isEmpty || p.paperKind == paperKind)
        .map((p) => p.copyWith(studentId: studentId))
        .toList();
  }

  @override
  Future<StandalonePaperSessionState?> fetchLatestStandalonePaperSession({
    required String token,
    required String paperId,
  }) async => sittingStatus == null
      ? null
      : StandalonePaperSessionState.fromJson({
          'id': '$paperId-attempt',
          'paperId': mismatchedPaper ?? paperId,
          'status': sittingStatus,
          'attemptNumber': 2,
          'submittedAt': ['submitted', 'time_expired'].contains(sittingStatus)
              ? '2026-12-17T10:30:00Z'
              : null,
          'totalItems': 3,
          'answeredCount': 1,
          'responses': [],
        });

  @override
  Future<StandalonePaperDraft> publishStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    if (rejectPublish) throw Exception('Publishing was rejected by the server');
    publishedIds.add(paperId);
    final saved = papers
        .firstWhere((p) => p.id == paperId)
        .copyWith(status: 'published');
    papers = [for (final p in papers) p.id == paperId ? saved : p];
    return saved;
  }
}

Future<void> _pump(
  WidgetTester tester,
  _PaperApi api, {
  Size size = const Size(1440, 1800),
  StudentSummary student = _student,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey(student.id),
      theme: AppTheme.lightTheme,
      home: StandalonePaperLibraryScreen(
        session: _session,
        student: student,
        api: api,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> pickPaper(WidgetTester tester, String title) async {
  final field = find.byWidgetPredicate(
    (w) =>
        w is DropdownButtonFormField<String> &&
        w.key.toString().contains('paper-selection-'),
  );
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(title).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final status in [
    null,
    'active',
    'locked',
    'submitted',
    'time_expired',
  ]) {
    testWidgets(
      'Teacher library download action for $status uses selected attempt',
      (tester) async {
        final api = _PaperApi()..sittingStatus = status;
        await _pump(tester, api);
        await pickPaper(tester, 'Business published');
        await tester.pumpAndSettle();
        final label = status == null
            ? 'Print blank worksheet (not started)'
            : 'Print student progress';
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          api.downloads.single,
          'learner:test-live:${status == null ? '' : 'test-live-attempt'}:true:${status == null}',
        );
        expect(
          find.text('Download student result'),
          ['submitted', 'time_expired'].contains(status)
              ? findsOneWidget
              : findsNothing,
        );
        if (['submitted', 'time_expired'].contains(status)) {
          await tester.ensureVisible(find.text('Download student result'));
          await tester.tap(find.text('Download student result'));
          await tester.pumpAndSettle();
          expect(
            api.downloads.last,
            'learner:test-live:test-live-attempt:false:false',
          );
        }
      },
    );
  }
  testWidgets('mismatched attempt is not exposed after refresh', (
    tester,
  ) async {
    final api = _PaperApi()..sittingStatus = 'submitted';
    await _pump(tester, api);
    await pickPaper(tester, 'Business published');
    await tester.pumpAndSettle();
    api.mismatchedPaper = 'different-learner-paper';
    await tester.ensureVisible(find.text('Refresh session'));
    await tester.tap(find.text('Refresh session'));
    await tester.pumpAndSettle();
    expect(find.text('Download student result'), findsNothing);
    expect(find.text('Print student progress'), findsNothing);
  });
  testWidgets('switching learners and papers resolves current selection', (
    tester,
  ) async {
    final api = _PaperApi()..sittingStatus = 'submitted';
    for (final learner in [
      _student,
      const StudentSummary(
        id: 'learner-beta',
        name: 'Learner Beta',
        xp: 0,
        streak: 0,
      ),
    ]) {
      await _pump(tester, api, student: learner);
      await pickPaper(tester, 'Business published');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Download student result'));
      await tester.tap(find.text('Download student result'));
      await tester.pumpAndSettle();
      expect(
        api.downloads.last,
        '${learner.id}:test-live:test-live-attempt:false:false',
      );
      await pickPaper(tester, 'Business draft');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Download student result'));
      await tester.tap(find.text('Download student result'));
      await tester.pumpAndSettle();
      expect(
        api.downloads.last,
        '${learner.id}:test-draft:test-draft-attempt:false:false',
      );
    }
  });
}
