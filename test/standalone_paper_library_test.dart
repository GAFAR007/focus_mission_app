/**
 * WHAT: Exercises teacher Test and Exam browsing, preview, and publishing.
 * WHY: A teacher must open the right learner's saved questions and retain the
 * existing publishing checks while combining subject, type, and status filters.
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
import 'package:focus_mission_app/shared/widgets/safe_link_text.dart';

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
  bool failLoad = false;
  bool rejectPublish = false;
  bool rejectUnpublish = false;
  final updatedIds = <String>[];
  final unpublishedIds = <String>[];
  final savedPictures = <String>[];

  List<StandalonePaperDraft> available = [];
  final reusedIds = <String>[];
  bool rejectReuse = false;

  @override
  Future<List<StandalonePaperDraft>> fetchReusableStandalonePapers({
    required String token,
    required String studentId,
  }) async => available;

  @override
  Future<StandalonePaperDraft> reuseStandalonePaper({
    required String token,
    required String paperId,
    required String studentId,
    required DateTime expectedUpdatedAt,
  }) async {
    if (rejectReuse) throw Exception('Source changed. Refresh papers.');
    reusedIds.add(paperId);
    final source = available.firstWhere((p) => p.id == paperId);
    final copied = source.copyWith(
      id: 'copy-${reusedIds.length}',
      studentId: studentId,
      status: 'draft',
      targetDate: '',
    );
    papers = [...papers, copied];
    return copied;
  }

  @override
  Future<List<ReportUnitOption>> fetchStandalonePaperUnits({
    required String token,
    required String studentId,
    required String subjectId,
  }) async => [
    ReportUnitOption(
      id: '$subjectId-11',
      title: '$subjectId online',
      unitNumber: 11,
      criteria: const [],
    ),
    ReportUnitOption(
      id: '$subjectId-12',
      title: '$subjectId operations',
      unitNumber: 12,
      criteria: const [],
    ),
  ];

  final assignments = <String>[];
  @override
  Future<StandalonePaperDraft> assignStandalonePaperUnit({
    required String token,
    required String paperId,
    required String studentId,
    required String unitId,
    required String expectedUnitId,
  }) async {
    assignments.add('$studentId:$paperId:$unitId:$expectedUnitId');
    final saved = papers
        .firstWhere((p) => p.id == paperId)
        .copyWith(unitId: unitId, unitTitle: 'business online', unitNumber: 11);
    papers = [for (final p in papers) p.id == paperId ? saved : p];
    return saved;
  }

  @override
  Future<void> deleteStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    papers = papers.where((p) => p.id != paperId).toList();
  }

  @override
  Future<StandalonePaperDraft> updateStandalonePaperImage({
    required String token,
    required String paperId,
    required int itemIndex,
    required String imageDataUrl,
    required String imageDescription,
  }) async {
    savedPictures.add('$paperId:$itemIndex');
    return papers.firstWhere((p) => p.id == paperId);
  }

  @override
  Future<StandalonePaperDraft> updateStandalonePaper({
    required String token,
    required String paperId,
    required String sessionType,
    required String title,
    required String teacherNote,
    required String sourceUnitText,
    required String sourceRawText,
    required String sourceFileName,
    required String sourceFileType,
    required String targetDate,
    required int durationMinutes,
    required List<StandalonePaperItem> items,
  }) async {
    final old = papers.firstWhere((p) => p.id == paperId);
    if (!old.isDraft) throw Exception('Unpublish first');
    final saved = old.copyWith(
      title: title,
      teacherNote: teacherNote,
      sourceUnitText: sourceUnitText,
      sessionType: sessionType,
      targetDate: targetDate,
      durationMinutes: durationMinutes,
      items: items,
    );
    updatedIds.add(paperId);
    papers = [for (final p in papers) p.id == paperId ? saved : p];
    return saved;
  }

  @override
  Future<StandalonePaperDraft> unpublishStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    if (rejectUnpublish) {
      throw Exception('Active sitting prevents unpublishing');
    }
    unpublishedIds.add(paperId);
    final saved = papers
        .firstWhere((p) => p.id == paperId)
        .copyWith(status: 'draft');
    papers = [for (final p in papers) p.id == paperId ? saved : p];
    return saved;
  }

  @override
  Future<List<StandalonePaperDraft>> fetchStandalonePapers({
    required String token,
    required String studentId,
    required String paperKind,
  }) async {
    requests.add('$studentId:$paperKind');
    if (failLoad) throw Exception('Could not load saved papers');
    return papers
        .where((p) => p.paperKind == paperKind && p.studentId == studentId)
        .toList();
  }

  @override
  Future<StandalonePaperSessionState?> fetchLatestStandalonePaperSession({
    required String token,
    required String paperId,
  }) async => null;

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
  List<StudentSummary> students = const [],
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: StandalonePaperLibraryScreen(
        session: _session,
        student: _student,
        students: students,
        api: api,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.testTextInput.hide();
  // WHY: Settle keyboard and focus scrolling before measuring the target.
  await tester.pumpAndSettle();
  final target = find.text(label).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _previewText(String text) => find.byWidgetPredicate(
  (widget) => widget is SafeLinkText && widget.text == text,
);

bool _promptIsReadOnly(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'Prompt'),
        matching: find.byType(TextField),
      ),
    )
    .readOnly;

Future<void> _pick(WidgetTester tester, String keyPrefix, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final target = find
      .byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.key.toString().contains(keyPrefix),
      )
      .first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(label).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  testWidgets(
    'empty learner can browse unit-sorted subject variations and add an independent draft',
    (tester) async {
      final api = _PaperApi()..papers = [];
      api.available = [
        _paper('source-eleven', 'Business eleven', 'TEST', 'draft').copyWith(
          studentId: 'source-learner',
          unitId: 'business-11',
          unitNumber: 11,
          unitTitle: 'business online',
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
        _paper('source-two', 'Business two', 'EXAM', 'published').copyWith(
          studentId: 'source-learner',
          unitId: 'business-2',
          unitNumber: 2,
          unitTitle: 'Business introduction',
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
      ];
      await _pump(tester, api);
      expect(find.text('Available subject papers'), findsOneWidget);
      expect(find.textContaining('No Tests or Exams match'), findsOneWidget);
      final pickerField = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.key.toString().contains('paper-source-'),
      );
      final picker = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: pickerField,
          matching: find.byType(DropdownButton<String>),
        ),
      );
      expect(picker.items!.map((i) => i.value), [
        'source-two',
        'source-eleven',
      ]);
      await _pick(tester, 'paper-source-', 'Business two');
      expect(
        api.reusedIds,
        isEmpty,
        reason: 'Choosing a variation must not create a draft',
      );
      await _tapText(tester, 'Add draft for this learner');
      expect(api.reusedIds, ['source-two']);
      final copy = api.papers.single;
      expect(copy.studentId, 'learner');
      expect(copy.paperKind, 'EXAM');
      expect(copy.status, 'draft');
      expect(copy.unitNumber, 2);
      expect(
        copy.items.map((i) => i.prompt),
        api.available.last.items.map((i) => i.prompt),
      );
      expect(api.available.last.studentId, 'source-learner');
      expect(api.available.last.status, 'published');
      expect(api.publishedIds, isEmpty);
      expect(find.byKey(const ValueKey('manage-paper-copy-1')), findsOneWidget);
      await _tapText(tester, 'Student copy');
      expect(_previewText('Expected answer: index.html'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reuse honours dirty draft guard and rejects stale sources without inventing papers',
    (tester) async {
      final api = _PaperApi();
      api.available = [
        _paper(
          'source',
          'Reusable Business',
          'TEST',
          'draft',
        ).copyWith(updatedAt: DateTime.utc(2026, 12, 1)),
      ];
      await _pump(tester, api);
      final prompt = find.widgetWithText(TextFormField, 'Prompt');
      await tester.ensureVisible(prompt);
      await tester.enterText(prompt, 'Keep my unsaved question');
      await _pick(tester, 'paper-source-', 'Reusable Business');
      await _tapText(tester, 'Add draft for this learner');
      await _tapText(tester, 'Keep editing');
      expect(api.reusedIds, isEmpty);
      expect(find.text('Keep my unsaved question'), findsOneWidget);
      api.rejectReuse = true;
      await _tapText(tester, 'Add draft for this learner');
      await _tapText(tester, 'Discard changes');
      expect(api.reusedIds, isEmpty);
      expect(api.papers.length, 4);
      expect(find.textContaining('Source changed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected draft opens immediately and copies retain unsaved controllers',
    (tester) async {
      final api = _PaperApi();
      await _pump(tester, api);
      final prompt = find.widgetWithText(TextFormField, 'Prompt');
      expect(prompt, findsOneWidget);
      await tester.ensureVisible(prompt);
      await tester.enterText(prompt, 'My unsaved question?');
      for (final mode in ['Teacher copy', 'Student copy']) {
        await _tapText(tester, mode);
        expect(_previewText('My unsaved question?'), findsOneWidget);
        expect(_previewText('A) Alpha'), findsOneWidget);
        expect(_previewText('D) Delta'), findsOneWidget);
        expect(
          _previewText('Correct answer: B) Beta'),
          mode == 'Teacher copy' ? findsOneWidget : findsNothing,
        );
      }
      await _tapText(tester, 'Edit draft');
      expect(
        tester.widget<TextFormField>(prompt).controller!.text,
        'My unsaved question?',
      );
      expect(api.updatedIds, isEmpty);
      expect(api.publishedIds, isEmpty);
      await _tapText(tester, 'Save Test draft');
      expect(api.updatedIds, ['test-draft']);
      expect(api.papers.first.items.first.prompt, 'My unsaved question?');
      expect(find.byType(StandalonePaperLibraryScreen), findsOneWidget);
    },
  );

  testWidgets('unsaved changes cannot be published before saving', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    final prompt = find.widgetWithText(TextFormField, 'Prompt');
    await tester.ensureVisible(prompt);
    await tester.enterText(prompt, 'Unsaved changes');
    await _tapText(tester, 'Publish Test');
    expect(
      find.text('Save the draft before publishing your changes.'),
      findsOneWidget,
    );
    expect(api.publishedIds, isEmpty);
  });

  testWidgets(
    'deleting the selected draft chooses another saved paper without inventing a draft',
    (tester) async {
      final api = _PaperApi();
      await _pump(tester, api);
      await _tapText(tester, 'Delete draft');
      expect(api.papers.any((p) => p.id == 'test-draft'), false);
      expect(
        find.byKey(const ValueKey('manage-paper-test-live')),
        findsOneWidget,
      );
      expect(_previewText('Which link works?'), findsOneWidget);
      expect(api.updatedIds, isEmpty);
    },
  );

  testWidgets('paper dropdown changes the existing paper on the same screen', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    await _pick(tester, 'paper-selection-', 'Sport draft');
    expect(
      tester
          .widget<TextFormField>(
            find.widgetWithText(TextFormField, 'Exam title'),
          )
          .controller!
          .text,
      'Sport draft',
    );
    await _tapText(tester, 'View questions');
    expect(_previewText('Which link works?'), findsOneWidget);
    await _tapText(tester, 'Review paper');
    expect(find.widgetWithText(TextFormField, 'Prompt'), findsOneWidget);
    expect(api.updatedIds, isEmpty);
    expect(api.publishedIds, isEmpty);
    expect(find.byType(StandalonePaperLibraryScreen), findsOneWidget);
  });

  testWidgets('unsaved changes protect paper and filter switching', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    final prompt = find.widgetWithText(TextFormField, 'Prompt');
    await tester.ensureVisible(prompt);
    await tester.enterText(prompt, 'Keep this draft');
    await _tapText(tester, 'Exams');
    expect(find.text('Leave draft review?'), findsOneWidget);
    await _tapText(tester, 'Keep editing');
    expect(
      tester.widget<TextFormField>(prompt).controller!.text,
      'Keep this draft',
    );
    await _tapText(tester, 'Exams');
    await _tapText(tester, 'Discard changes');
    expect(find.widgetWithText(TextFormField, 'Exam title'), findsOneWidget);
    expect(api.papers.first.items.first.prompt, 'Which link works?');
    expect(api.updatedIds, isEmpty);
  });

  for (final kind in ['TEST', 'EXAM']) {
    testWidgets(
      '$kind written questions keep choices, guidance and original types',
      (tester) async {
        final api = _PaperApi();
        api.papers = api.papers
            .map(
              (p) => p.copyWith(
                items: [
                  p.items[0],
                  p.items[1].copyWith(
                    options: [
                      'index.html',
                      'main.html',
                      'about.html',
                      'contact.html',
                    ],
                  ),
                  p.items[2],
                ],
              ),
            )
            .toList();
        await _pump(tester, api, size: const Size(390, 900));
        await _tapText(tester, kind == 'TEST' ? 'Tests' : 'Exams');
        await _tapText(tester, 'Essay / Written');
        await _tapText(tester, 'Student copy');
        expect(_previewText('The Home page is _____.'), findsOneWidget);
        expect(_previewText('A) index.html'), findsOneWidget);
        expect(find.byKey(const ValueKey('review-question-0')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-question-2')),
        );
        await tester.tap(find.byKey(const ValueKey('review-question-2')));
        await tester.pumpAndSettle();
        expect(_previewText('Explain how to test the link.'), findsOneWidget);
        expect(find.text('Minimum 30 words'), findsOneWidget);
        expect(
          _previewText('Expected answer: Save and click the link.'),
          findsNothing,
        );
        await _tapText(tester, 'Teacher copy');
        expect(
          _previewText('Expected answer: Save and click the link.'),
          findsOneWidget,
        );
        await _tapText(tester, 'All Questions');
        expect(find.byKey(const ValueKey('review-question-0')), findsOneWidget);
        expect(api.updatedIds, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'unit filtering never writes; assignment is explicit and scoped',
    (tester) async {
      final api = _PaperApi();
      api.papers[1] = api.papers[1].copyWith(
        unitId: 'business-11',
        unitTitle: 'business online',
        unitNumber: 11,
      );
      await _pump(tester, api);
      await _pick(tester, 'paper-unit-', 'Unit 11 – business online');
      expect(
        find.byKey(const ValueKey('manage-paper-test-live')),
        findsOneWidget,
      );
      expect(api.assignments, isEmpty);
      await _pick(tester, 'paper-unit-', 'Unit 12 – business operations');
      expect(find.textContaining('No Tests or Exams match'), findsOneWidget);
      expect(find.byType(StandalonePaperScreen), findsNothing);
      await _pick(tester, 'paper-unit-', 'Unit not assigned');
      // WHY: Unit choices are the selected paper's actual subject units, and
      // picking one is pending until the teacher explicitly saves the link.
      final prompt = find.widgetWithText(TextFormField, 'Prompt');
      await tester.ensureVisible(prompt);
      await tester.enterText(prompt, 'My unsaved question stays here');
      await _pick(tester, 'paper-assigned-unit-', 'Unit 11 – business online');
      expect(api.assignments, isEmpty);
      await _tapText(tester, 'Save unit assignment');
      expect(api.assignments, ['learner:test-draft:business-11:']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'Prompt'))
            .controller!
            .text,
        'My unsaved question stays here',
      );
      expect(api.papers[1].unitId, 'business-11');
      expect(api.papers[2].unitId, '');
      expect(api.updatedIds, isEmpty);
      expect(api.publishedIds, isEmpty);
    },
  );

  testWidgets(
    'published paper is readonly until authorized unpublish succeeds',
    (tester) async {
      final api = _PaperApi()..rejectUnpublish = true;
      await _pump(tester, api);
      await _pick(tester, 'paper-selection-', 'Business published');
      expect(_previewText('Which link works?'), findsOneWidget);
      await _tapText(tester, 'Edit draft');
      expect(_promptIsReadOnly(tester), true);
      await _tapText(tester, 'Unpublish Test to edit');
      expect(
        find.textContaining('Active sitting prevents unpublishing'),
        findsOneWidget,
      );
      expect(_promptIsReadOnly(tester), true);
      expect(api.unpublishedIds, isEmpty);
      await _tapText(tester, 'Save picture');
      expect(api.savedPictures, ['test-live:0']);
      api.rejectUnpublish = false;
      await _tapText(tester, 'Unpublish Test to edit');
      expect(api.unpublishedIds, ['test-live']);
      expect(_promptIsReadOnly(tester), false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'publishing uses the same paper and server rejection stays draft',
    (tester) async {
      final api = _PaperApi()..rejectPublish = true;
      await _pump(tester, api);
      await _tapText(tester, 'Publish Test');
      expect(
        find.textContaining('Publishing was rejected by the server'),
        findsOneWidget,
      );
      expect(api.publishedIds, isEmpty);
      api.rejectPublish = false;
      await _tapText(tester, 'Publish Test');
      expect(api.publishedIds, ['test-draft']);
      expect(find.text('Unpublish Test'), findsOneWidget);
      expect(find.byType(StandalonePaperLibraryScreen), findsOneWidget);
    },
  );

  testWidgets(
    'learner switch clears content and empty learner does not lose another learner papers',
    (tester) async {
      const other = StudentSummary(
        id: 'other',
        name: 'Learner Beta',
        xp: 0,
        streak: 0,
      );
      final api = _PaperApi();
      await _pump(tester, api, students: [_student, other]);
      await _pick(tester, 'paper-learner-', 'Learner Beta');
      expect(find.byType(StandalonePaperScreen), findsNothing);
      expect(find.textContaining('No Tests or Exams match'), findsOneWidget);
      expect(api.requests, containsAll(['other:TEST', 'other:EXAM']));
      await _pick(tester, 'paper-learner-', 'Learner Alpha');
      expect(find.widgetWithText(TextFormField, 'Prompt'), findsOneWidget);
      expect(api.papers.length, 4);
    },
  );

  testWidgets(
    'restores valid selected paper and uses latest update otherwise',
    (tester) async {
      final api = _PaperApi();
      api.papers[2] = api.papers[2].copyWith(updatedAt: DateTime(2027));
      await _pump(tester, api);
      expect(find.widgetWithText(TextFormField, 'Exam title'), findsOneWidget);
      await _pick(tester, 'paper-selection-', 'Business draft');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pump(tester, api);
      expect(find.widgetWithText(TextFormField, 'Test title'), findsOneWidget);
    },
  );

  testWidgets(
    'empty saved paper stays empty and refreshing removed paper clears editor',
    (tester) async {
      final api = _PaperApi();
      api.papers = [api.papers.first.copyWith(items: const [])];
      await _pump(tester, api);
      expect(find.textContaining('No questions'), findsWidgets);
      expect(find.widgetWithText(TextFormField, 'Prompt'), findsNothing);
      expect(api.updatedIds, isEmpty);
      api.papers = [];
      await tester.ensureVisible(find.byTooltip('Refresh papers'));
      await tester.tap(find.byTooltip('Refresh papers'));
      await tester.pumpAndSettle();
      expect(find.byType(StandalonePaperScreen), findsNothing);
    },
  );

  testWidgets('load error can retry and filters still compose on phone', (
    tester,
  ) async {
    final api = _PaperApi()..failLoad = true;
    await _pump(tester, api, size: const Size(390, 844));
    await _tapText(tester, 'Retry');
    api.failLoad = false;
    await _tapText(tester, 'Retry');
    await _tapText(tester, 'Exams');
    await _tapText(tester, 'Published');
    expect(
      find.byKey(const ValueKey('manage-paper-exam-live')),
      findsOneWidget,
    );
    await _pick(tester, 'paper-subject-', 'Business');
    expect(find.textContaining('No Tests or Exams match'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
