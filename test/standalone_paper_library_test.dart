/**
 * WHAT: Exercises teacher Test and Exam browsing, preview, and publishing.
 * WHY: A teacher must open the right learner's saved questions and retain the
 * existing publishing checks while combining subject, type, and status filters.
 * HOW: Pump the real library and editor using a synthetic, recording API.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    return papers.where((p) => p.paperKind == paperKind).toList();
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

void main() {
  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);
  testWidgets('a removed paper cannot become a blank editable draft', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    api.papers = [];
    await tester.tap(find.byKey(const ValueKey('manage-paper-test-draft')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This paper is no longer available'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Save Test draft'), findsNothing);
    await _tapText(tester, 'Back to papers');
    expect(find.text('0 papers'), findsOneWidget);
    expect(api.updatedIds, isEmpty);
  });

  testWidgets('question preview links directly to the same library editor', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    await tester.tap(find.byKey(const ValueKey('preview-paper-test-draft')));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Review & edit draft');
    expect(find.widgetWithText(TextFormField, 'Prompt'), findsOneWidget);
    expect(
      Navigator.of(tester.element(find.byType(StandalonePaperScreen))).canPop(),
      false,
    );
  });

  for (final kind in ['TEST', 'EXAM']) {
    final label = kind == 'TEST' ? 'Test' : 'Exam';
    final id = kind == 'TEST' ? 'test-draft' : 'exam-draft';
    testWidgets(
      '$kind edits all formats in the library and saves the same paper',
      (tester) async {
        final api = _PaperApi();
        await _pump(tester, api, size: const Size(390, 900));
        await _tapText(tester, kind == 'TEST' ? 'Tests' : 'Exams');
        await _tapText(tester, 'Drafts');
        final review = find.byKey(ValueKey('manage-paper-$id'));
        await tester.scrollUntilVisible(review.hitTestable(), 250);
        await tester.tap(review);
        await tester.pumpAndSettle();
        expect(
          Navigator.of(
            tester.element(find.byType(StandalonePaperScreen)),
          ).canPop(),
          false,
        );
        final prompt = find.widgetWithText(TextFormField, 'Prompt');
        await tester.ensureVisible(prompt);
        await tester.enterText(prompt, 'My revised question?');
        await _tapText(tester, 'Teacher preview');
        expect(_previewText('My revised question?'), findsOneWidget);
        expect(_previewText('Correct answer: B) Beta'), findsOneWidget);
        await _tapText(tester, 'Student preview');
        expect(_previewText('My revised question?'), findsOneWidget);
        expect(_previewText('Correct answer: B) Beta'), findsNothing);
        expect(find.text('Answer & marking notes'), findsNothing);
        await _tapText(tester, 'Edit draft');
        expect(
          tester.widget<TextFormField>(prompt).controller!.text,
          'My revised question?',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-type-FILL_GAP')),
        );
        await tester.tap(find.byKey(const ValueKey('review-type-FILL_GAP')));
        await tester.pumpAndSettle();
        final gapPrompt = find.widgetWithText(
          TextFormField,
          'Prompt with blank',
        );
        await tester.ensureVisible(gapPrompt);
        await tester.enterText(gapPrompt, 'Our file is _____.');
        await _tapText(tester, 'Multiple-choice support');
        for (final entry in [
          'index.html',
          'main.html',
          'about.html',
          'contact.html',
        ].indexed) {
          final field = find.widgetWithText(
            TextFormField,
            'Essay option ${String.fromCharCode(65 + entry.$1)}',
          );
          await tester.ensureVisible(field);
          await tester.enterText(field, entry.$2);
        }

        await _tapText(tester, 'Student preview');
        expect(_previewText('Our file is _____.'), findsOneWidget);
        expect(_previewText('A) index.html'), findsOneWidget);
        expect(_previewText('Expected answer: index.html'), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-type-THEORY')),
        );
        await tester.tap(find.byKey(const ValueKey('review-type-THEORY')));
        await tester.pumpAndSettle();
        await _tapText(tester, 'Edit draft');
        await tester.ensureVisible(prompt);
        await tester.enterText(prompt, 'Explain the revised check.');
        await _tapText(tester, 'Teacher preview');
        expect(
          _previewText('Expected answer: Save and click the link.'),
          findsOneWidget,
        );
        await _tapText(tester, 'Student preview');
        expect(
          _previewText('Expected answer: Save and click the link.'),
          findsNothing,
        );
        expect(find.text('Minimum 30 words'), findsOneWidget);
        await _tapText(tester, 'Save $label draft');
        expect(api.updatedIds, [id]);
        final saved = api.papers.firstWhere((p) => p.id == id);
        expect(saved.items.map((i) => i.prompt), [
          'My revised question?',
          'Our file is _____.',
          'Explain the revised check.',
        ]);
        expect(saved.items[0].correctIndex, 1);
        expect(saved.items[1].expectedAnswer, 'index.html');
        expect(saved.items[1].options, [
          'index.html',
          'main.html',
          'about.html',
          'contact.html',
        ]);
        await _tapText(tester, 'Back to papers');
        expect(find.text('Leave draft review?'), findsNothing);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Drafts'))
              .selected,
          true,
        );
        await tester.scrollUntilVisible(review.hitTestable(), 250);
        await tester.tap(review);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextFormField>(prompt).controller!.text,
          'My revised question?',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('leaving protects unsaved changes and publishing requires save', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    await tester.tap(find.byKey(const ValueKey('manage-paper-test-draft')));
    await tester.pumpAndSettle();
    final prompt = find.widgetWithText(TextFormField, 'Prompt');
    await tester.enterText(prompt, 'Keep my draft changes.');
    await _tapText(tester, 'Publish Test');
    expect(api.publishedIds, isEmpty);
    expect(
      find.text('Save the draft before publishing your changes.'),
      findsOneWidget,
    );
    await _tapText(tester, 'Back to papers');
    expect(find.text('Leave draft review?'), findsOneWidget);
    await _tapText(tester, 'Keep editing');
    expect(
      tester.widget<TextFormField>(prompt).controller!.text,
      'Keep my draft changes.',
    );
    await _tapText(tester, 'Back to papers');
    await _tapText(tester, 'Discard changes');
    expect(find.byType(StandalonePaperScreen), findsNothing);
    expect(api.updatedIds, isEmpty);
    expect(api.papers.first.items.first.prompt, 'Which link works?');
  });

  testWidgets(
    'published preview respects rejected unpublish before enabling edits',
    (tester) async {
      final api = _PaperApi()..rejectUnpublish = true;
      await _pump(tester, api);
      await tester.tap(find.byKey(const ValueKey('manage-paper-test-live')));
      await tester.pumpAndSettle();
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
      expect(find.widgetWithText(TextFormField, 'Prompt'), findsOneWidget);
      expect(_promptIsReadOnly(tester), false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'loads this learner and composes subject, status and paper filters',
    (tester) async {
      final api = _PaperApi();
      await _pump(tester, api);
      expect(api.requests, containsAll(['learner:TEST', 'learner:EXAM']));
      expect(find.text('4 papers'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('2 papers'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sport').last);
      await tester.pumpAndSettle();
      expect(find.text('Sport draft'), findsOneWidget);
      expect(find.text('Business draft'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Tests'));
      await tester.pumpAndSettle();
      expect(find.text('0 papers'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Exams'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Published'));
      await tester.pumpAndSettle();
      expect(find.text('Sport published'), findsOneWidget);
      expect(find.text('Sport draft'), findsNothing);
    },
  );

  testWidgets('published questions and answer keys have a read-only preview', (
    tester,
  ) async {
    final api = _PaperApi();
    await _pump(tester, api);
    await tester.tap(find.byKey(const ValueKey('preview-paper-test-live')));
    await tester.pumpAndSettle();
    expect(
      find.text('Published · 3 questions · Read-only preview'),
      findsOneWidget,
    );
    expect(find.text('Which link works?'), findsOneWidget);
    expect(find.text('The Home page is _____.'), findsOneWidget);
    expect(find.text('Explain how to test the link.'), findsOneWidget);
    expect(find.text('Minimum 30 words'), findsOneWidget);
    await tester.tap(find.text('Answer & marking notes').first);
    await tester.pumpAndSettle();
    expect(find.text('Correct answer: B) Beta'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(api.publishedIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'review opens the chosen draft and publishing refreshes the library',
    (tester) async {
      final api = _PaperApi();
      await _pump(tester, api);
      await tester.tap(find.byKey(const ValueKey('manage-paper-exam-draft')));
      await tester.pumpAndSettle();
      expect(find.text('Exam builder'), findsOneWidget);
      final title = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Exam title'),
      );
      expect(title.controller!.text, 'Sport draft');
      final publish = find.text('Publish Exam');
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(api.publishedIds, ['exam-draft']);
      expect(find.text('Unpublish Exam'), findsOneWidget);
      final back = find.byTooltip('Back');
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('Sport draft'), findsNothing);
      expect(find.text('1 paper'), findsOneWidget);
    },
  );

  testWidgets('server rejection does not mark a draft published', (
    tester,
  ) async {
    final api = _PaperApi()..rejectPublish = true;
    await _pump(tester, api);
    await tester.tap(find.byKey(const ValueKey('manage-paper-test-draft')));
    await tester.pumpAndSettle();
    final publish = find.text('Publish Test');
    await tester.ensureVisible(publish);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Publishing was rejected by the server'),
      findsOneWidget,
    );
    expect(api.publishedIds, isEmpty);
    expect(find.text('Publish Test'), findsOneWidget);
  });

  testWidgets('load errors offer retry and filters wrap on phones', (
    tester,
  ) async {
    final api = _PaperApi()..failLoad = true;
    await _pump(tester, api, size: const Size(390, 844));
    // WHY: The shared workspace heading can place the retry card below the fold.
    await tester.scrollUntilVisible(find.text('Retry'), 180);
    expect(find.text('Retry'), findsOneWidget);
    api.failLoad = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Exams'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Exams'));
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Published'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Published'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('1 paper'), 160);
    expect(find.text('1 paper'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
