/**
 * WHAT: Exercises merged Test and Exam controls and teacher session recovery.
 * WHY: Refresh, reset and resume must target the selected learner's saved paper,
 * including published papers whose student has not begun a sitting yet.
 * HOW: Pump the real library and editor using a synthetic, recording API.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  Future<List<ReportUnitOption>> fetchStandalonePaperUnits({
    required String token,
    required String studentId,
    required String subjectId,
  }) async => const [];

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
  final refreshedIds = <String>[];
  final resetIds = <String>[];
  StandalonePaperSessionState? latest;

  @override
  Future<StandalonePaperSessionState> resetStandalonePaperSession({
    required String token,
    required String sessionId,
  }) async {
    resetIds.add(sessionId);
    return StandalonePaperSessionState.fromJson({
      'id': sessionId,
      'paperId': latest!.paperId,
      'status': 'reset',
    });
  }

  @override
  Future<void> reinstateStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    reinstatedIds.add(paperId);
  }

  bool failLoad = false;
  bool rejectPublish = false;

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
  }) async {
    requests.add('$studentId:$paperKind');
    if (failLoad) throw Exception('Could not load saved papers');
    return papers.where((p) => p.paperKind == paperKind).toList();
  }

  @override
  Future<StandalonePaperSessionState?> fetchLatestStandalonePaperSession({
    required String token,
    required String paperId,
  }) async {
    refreshedIds.add(paperId);
    return latest;
  }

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
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: StandalonePaperLibraryScreen(
        session: _session,
        student: _student,
        api: api,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('teacher can reinstate a published paper with no saved attempt', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Published'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Published'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('manage-paper-test-live')),
    );
    await tester.tap(find.byKey(const ValueKey('manage-paper-test-live')));
    await tester.pumpAndSettle();
    final reset = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Reset session'),
    );
    expect(reset.onPressed, isNull);
    await tester.ensureVisible(find.text('Refresh session'));
    await tester.tap(find.text('Refresh session'));
    await tester.pumpAndSettle();
    expect(api.refreshedIds.last, 'test-live');
    expect(api.resetIds, isEmpty);
    final button = find.text('Reinstate / resume');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Reinstate / resume test'), findsOneWidget);
    await tester.tap(find.text('Reinstate / resume').last);
    await tester.pumpAndSettle();
    expect(api.reinstatedIds, ['test-live']);
    expect(
      find.text(
        'Paper reinstated. The student can resume from their dashboard.',
      ),
      findsOneWidget,
    );
  });
  for (final kind in ['TEST', 'EXAM']) {
    testWidgets(
      '$kind merged actions refresh and reset only the selected sitting',
      (tester) async {
        final api = _PaperApi();
        final paper = api.papers.firstWhere(
          (p) => p.paperKind == kind && !p.isDraft,
        );
        api.papers = [paper];
        api.latest = StandalonePaperSessionState.fromJson({
          'id': 'sitting-${paper.id}',
          'paperId': paper.id,
          'status': 'submitted',
          'totalItems': 3,
          'answeredCount': 3,
          'resultPackageId': 'saved-result',
        });
        await _pump(
          tester,
          api,
          size: kind == 'TEST' ? const Size(1440, 1800) : const Size(420, 900),
        );
        final panel = find.byKey(const ValueKey('paper-actions'));
        for (final label in [
          'Reinstate / resume',
          'Refresh session',
          'Reset session',
          'Populate essay',
          'Save unit assignment',
        ]) {
          expect(
            find.descendant(of: panel, matching: find.text(label)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: panel, matching: find.text(paper.title)),
          findsOneWidget,
        );
        expect(api.resetIds, isEmpty);
        final before = api.refreshedIds.length;
        await tester.ensureVisible(find.text('Refresh session'));
        await tester.tap(find.text('Refresh session'));
        await tester.pumpAndSettle();
        expect(api.refreshedIds.length, before + 1);
        expect(api.refreshedIds.last, paper.id);
        await tester.ensureVisible(find.text('Reset session'));
        await tester.tap(find.text('Reset session'));
        await tester.pumpAndSettle();
        expect(api.resetIds, ['sitting-${paper.id}']);
        expect(api.publishedIds, isEmpty);
        expect(api.reinstatedIds, isEmpty);
        expect(find.text('Result saved'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
