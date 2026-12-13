/**
 * WHAT: Exercises the shared Test/Exam workspace on phones and desktops.
 * WHY: Presentation changes must preserve consent, saved answers, navigation,
 * timers and teacher authoring controls in light and mixed dark appearances.
 * HOW: Pump real screens with recording offline APIs and optionally capture PNGs.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/standalone_paper_play_screen.dart';
import 'package:focus_mission_app/features/teacher/models/standalone_paper_models.dart';
import 'package:focus_mission_app/features/teacher/presentation/standalone_paper_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/widgets/focus_scaffold.dart';
import 'package:focus_mission_app/shared/widgets/student_answer_input.dart';

const _captureDir = String.fromEnvironment('FOCUS_PAPER_CAPTURE_DIR');
final _captureKey = GlobalKey();
const _student = AuthSession(
  token: 'fixture',
  user: AppUser(id: 'learner', name: 'Learner', role: 'student'),
);
const _teacher = AuthSession(
  token: 'fixture',
  user: AppUser(id: 'teacher', name: 'Teacher', role: 'teacher'),
);
const _learner = StudentSummary(
  id: 'learner',
  name: 'Learner',
  xp: 0,
  streak: 0,
);

Map<String, dynamic> _paper(String kind) => {
  'id': kind,
  'title': 'Business ${kind == 'EXAM' ? 'Exam' : 'Test'}',
  'paperKind': kind,
  'sessionType': 'morning',
  'targetDate': '2026-12-06',
  'status': 'draft',
  'studentId': 'learner',
  'teacherId': 'teacher',
  'durationMinutes': 30,
  'itemCount': 3,
  'subject': {'id': 'business', 'name': 'Business'},
  'teacherNote': 'Take your time and check each answer.',
  'sourceUnitText':
      'Online shops let customers compare products and place orders from home.',
  'items': [
    {
      'itemIndex': 0,
      'itemType': 'OBJECTIVE',
      'learningText':
          'Customers use online shops to compare and order products.',
      'prompt': 'How can an online shop help its customers?',
      'options': [
        'Order from home',
        'Hide all prices',
        'Remove product details',
        'Close every page',
      ],
      'correctIndex': 0,
    },
    {
      'itemIndex': 1,
      'itemType': 'FILL_GAP',
      'prompt': 'A customer places an _____.',
      'expectedAnswer': 'order',
    },
    {
      'itemIndex': 2,
      'itemType': 'THEORY',
      'learningText': 'Think about convenience and clear information.',
      'prompt': 'Explain why clear product information helps a customer.',
      'minWordCount': 10,
      'expectedAnswer': 'Customers compare information before buying.',
    },
  ],
};

class _PaperApi extends FocusMissionApi {
  @override
  Future<List<ReportUnitOption>> fetchStandalonePaperUnits({
    required String token,
    required String studentId,
    required String subjectId,
  }) async => const [];

  _PaperApi(
    this.kind, {
    this.essayChoices = false,
    Duration? duration = const Duration(minutes: 30),
  }) : endsAt = duration == null
           ? null
           : DateTime.now().add(duration).toUtc().toIso8601String();
  final String kind;
  final bool essayChoices;
  int starts = 0, current = 0;
  final saved = <int, Map<String, dynamic>>{};
  String status = 'active';
  final String? endsAt;
  StartedStandalonePaperSession state() =>
      StartedStandalonePaperSession.fromJson({
        'paper': essayChoices
            ? (_paper(kind)
                ..['items'][1]['options'] = [
                  'payment',
                  'account',
                  'order',
                  'review',
                ])
            : _paper(kind),
        'session': {
          'id': 'sitting',
          'status': status,
          'totalItems': 3,
          'currentItemIndex': current,
          'answeredCount': saved.length,
          'endsAt': endsAt,
          'responses': saved.values.toList(),
        },
      });
  @override
  Future<StartedStandalonePaperSession> startStandalonePaperSession({
    required String token,
    required String studentId,
    required String paperId,
  }) async {
    starts++;
    return state();
  }

  @override
  Future<StartedStandalonePaperSession> saveStandalonePaperSessionProgress({
    required String token,
    required String studentId,
    required String sessionId,
    required int itemIndex,
    int? selectedOptionIndex,
    String? textAnswer,
    bool? flagged,
    int? currentItemIndex,
  }) async {
    current = currentItemIndex ?? current;
    saved[itemIndex] = {
      ...?saved[itemIndex],
      'itemIndex': itemIndex,
      'itemType': (_paper(kind)['items'] as List)[itemIndex]['itemType'],
      'selectedOptionIndex': ?selectedOptionIndex,
      'textAnswer': ?textAnswer,
      'flagged': ?flagged,
      if (selectedOptionIndex != null) 'isCorrect': selectedOptionIndex == 0,
    };
    return state();
  }

  @override
  Future<StartedStandalonePaperSession> getStandalonePaperSession({
    required String token,
    required String studentId,
    required String sessionId,
  }) async => state();
  @override
  Future<List<StandalonePaperDraft>> fetchReusableStandalonePapers({
    required String token,
    required String studentId,
  }) async => [
    for (final kind in ['TEST', 'EXAM'])
      StandalonePaperDraft.fromJson({
        ..._paper(kind),
        'id': 'variation-$kind',
        'unitId': 'business-2',
        'unit': {
          'id': 'business-2',
          'unitNumber': 2,
          'title': 'Business introduction',
        },
        'updatedAt': '2026-12-01T00:00:00.000Z',
      }),
  ];

  @override
  Future<List<StandalonePaperDraft>> fetchStandalonePapers({
    required String token,
    required String studentId,
    required String paperKind,
  }) async => [StandalonePaperDraft.fromJson(_paper(paperKind))];
  @override
  Future<StandalonePaperSessionState?> fetchLatestStandalonePaperSession({
    required String token,
    required String paperId,
  }) async => null;
}

Future<void> _pump(
  WidgetTester tester,
  Widget child,
  Size size,
  Brightness brightness, {
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _captureKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.testTextInput.hide();
  await tester.pumpAndSettle();
  final finder = find.text(text).first;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  final boundary =
      _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_captureDir).create(recursive: true);
    await File(
      '$_captureDir/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  for (final duration in [const Duration(minutes: 90), null]) {
    testWidgets('digital clock respects server limit $duration', (
      tester,
    ) async {
      final api = _PaperApi('EXAM', duration: duration);
      await _pump(
        tester,
        StandalonePaperPlayScreen(session: _student, paperId: 'EXAM', api: api),
        const Size(420, 900),
        Brightness.dark,
      );
      final clock = tester.widget<Text>(
        find.byKey(const ValueKey('paper-digital-timer')),
      );
      if (duration == null) {
        expect(clock.data, 'No time limit');
      } else {
        expect(clock.data, matches(RegExp(r'^01:(29|30):[0-5][0-9]$')));
        expect(
          clock.style!.fontFeatures,
          contains(const ui.FontFeature.tabularFigures()),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final width in [320.0, 1512.0]) {
    testWidgets('45-question progress fits width $width', (tester) async {
      await _pump(
        tester,
        const LearningWorkspace(
          child: Scaffold(
            body: LearningProgressStrip(
              label: 'Exam',
              completed: 12,
              total: 45,
              current: 19,
            ),
          ),
        ),
        Size(width, 1400),
        Brightness.dark,
      );
      expect(find.text('27%'), findsOneWidget);
      expect(find.text('45'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  setUpAll(() async {
    final font = FontLoader('Inter');
    for (final weight in [400, 600, 700, 800, 900]) {
      font.addFont(rootBundle.load('assets/Inter-$weight.ttf'));
    }
    await font.load();
    if (_captureDir.isNotEmpty) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
      await icons.load();
    }
  });
  for (final kind in ['TEST', 'EXAM']) {
    for (final size in [const Size(420, 900), const Size(1512, 982)]) {
      testWidgets('$kind essay choices preserve writing ${size.width}', (
        tester,
      ) async {
        final api = _PaperApi(kind, essayChoices: true)..current = 1;
        await _pump(
          tester,
          StandalonePaperPlayScreen(session: _student, paperId: kind, api: api),
          size,
          Brightness.dark,
        );
        final choice = find.byKey(const ValueKey('essay-option-2'));
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(api.saved[1]!['textAnswer'], 'order');
        expect(api.saved[1]!['selectedOptionIndex'], isNull);
        await tester.ensureVisible(
          find.byKey(const ValueKey('essay-answer-choices')),
        );
        await tester.pumpAndSettle();
        await _capture(
          tester,
          '${kind.toLowerCase()}-essay-choices-${size.width.toInt()}',
        );
        await _tap(tester, 'Written answer');
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField))
              .controller!
              .text,
          'order',
        );
        await tester.ensureVisible(find.byType(TextFormField));
        await tester.enterText(
          find.byType(TextFormField),
          'My own written answer',
        );
        final modes = find.byKey(const ValueKey('essay-answer-choices'));
        await tester.ensureVisible(modes);
        await tester.tap(modes);
        await tester.pumpAndSettle();
        await _tap(tester, 'Written answer');
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField))
              .controller!
              .text,
          'My own written answer',
        );
        await _tap(tester, 'Next question');
        await _tap(tester, 'Previous');
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField))
              .controller!
              .text,
          'My own written answer',
        );
        expect(api.saved[1]!['textAnswer'], 'My own written answer');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
    testWidgets('$kind theme switch keeps the sitting and live writing', (
      tester,
    ) async {
      final api = _PaperApi(kind)..current = 2;
      await _pump(
        tester,
        StandalonePaperPlayScreen(session: _student, paperId: kind, api: api),
        const Size(420, 900),
        Brightness.dark,
      );
      await tester.ensureVisible(find.byType(TextFormField));
      await tester.enterText(
        find.byType(TextFormField),
        'My own answer stays here.',
      );
      await tester.tap(find.byTooltip('Switch theme'));
      await tester.pumpAndSettle();
      expect(api.starts, 1);
      expect(api.current, 2);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        'My own answer stays here.',
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(api.saved[2]!['textAnswer'], 'My own answer stays here.');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    for (final brightness in Brightness.values) {
      for (final size in [
        const Size(1512, 982),
        const Size(420, 900),
        const Size(320, 900),
      ]) {
        final name =
            '${kind.toLowerCase()}-${size.width.toInt()}-${brightness.name}';
        testWidgets('$name saves all answer types and retains navigation', (
          tester,
        ) async {
          final api = _PaperApi(kind);
          await _pump(
            tester,
            StandalonePaperPlayScreen(
              session: _student,
              paperId: kind,
              api: api,
            ),
            size,
            brightness,
          );
          expect(find.byType(LearningBrandBar), findsOneWidget);
          expect(find.textContaining('Time left'), findsOneWidget);
          await _capture(tester, '$name-overview');
          Color? questionColor(int index) =>
              (tester
                          .widget<Container>(
                            find.byKey(
                              ValueKey('paper-progress-number-$index'),
                            ),
                          )
                          .decoration
                      as BoxDecoration)
                  .color;
          expect(questionColor(0), Colors.white.withValues(alpha: 0.92));
          await _tap(tester, 'Hide all prices');
          expect(questionColor(0), const Color(0xFFFFDAD6));
          await _tap(tester, 'Order from home');
          expect(api.saved[0]!['selectedOptionIndex'], 0);
          expect(questionColor(0), const Color(0xFFE8FFF0));
          await _capture(tester, '$name-objective');
          await _tap(tester, 'Flag question');
          expect(api.saved[0]!['flagged'], true);
          await _tap(tester, 'Fill the gap');
          await tester.ensureVisible(find.byType(TextFormField));
          await tester.enterText(find.byType(TextFormField), 'order');
          await tester.pump(const Duration(milliseconds: 800));
          await tester.pumpAndSettle();
          expect(api.saved[1]!['textAnswer'], 'order');
          await _capture(tester, '$name-fill-gap');
          await _tap(tester, 'Theory & essay');
          await tester.ensureVisible(find.byType(TextFormField));
          const writing =
              'Clear information helps customers compare the products before placing an order.';
          expect(find.byType(StudentAnswerInput), findsOneWidget);
          final answerField = tester.widget<TextField>(find.byType(TextField));
          expect(answerField.enableInteractiveSelection, isTrue);
          expect(
            answerField.selectionControls,
            same(StudentAnswerInput.selectionControls),
          );
          await tester.enterText(find.byType(TextFormField), writing);
          await _tap(tester, 'Multiple choice');
          await _tap(tester, 'Theory & essay');
          expect(
            tester
                .widget<TextFormField>(find.byType(TextFormField))
                .controller!
                .text,
            writing,
          );
          await tester.pump(const Duration(milliseconds: 800));
          await tester.pumpAndSettle();
          expect(api.saved[2]!['textAnswer'], writing);
          expect(find.text('Words 11'), findsOneWidget);
          await _capture(tester, '$name-theory');
          await _tap(tester, 'Previous');
          expect(
            tester
                .widget<TextFormField>(find.byType(TextFormField))
                .controller!
                .text,
            'order',
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
        testWidgets('$name waits for consent before starting timer', (
          tester,
        ) async {
          final api = _PaperApi(kind);
          await _pump(
            tester,
            StandalonePaperPlayScreen(
              session: _student,
              paperId: kind,
              api: api,
              initialAvailability: StandalonePaperAvailability.fromJson(
                _paper(kind),
              ),
            ),
            size,
            brightness,
          );
          expect(api.starts, 0);
          await _capture(tester, '$name-before-begin');
          await _tap(tester, 'I understand, begin');
          expect(api.starts, 1);
          expect(find.textContaining('Time left'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
  for (final brightness in Brightness.values) {
    for (final size in [
      const Size(1512, 982),
      const Size(420, 900),
      const Size(320, 900),
    ]) {
      testWidgets('teacher paper workspace ${brightness.name} ${size.width}', (
        tester,
      ) async {
        final api = _PaperApi('TEST');
        await _pump(
          tester,
          StandalonePaperLibraryScreen(
            session: _teacher,
            student: _learner,
            api: api,
          ),
          size,
          brightness,
          scale: size.width == 320 ? 2 : 1,
        );
        await _capture(
          tester,
          'library-${size.width.toInt()}-${brightness.name}',
        );
        await tester.ensureVisible(find.text('Available subject papers'));
        await tester.pumpAndSettle();
        await _capture(
          tester,
          'available-${size.width.toInt()}-${brightness.name}',
        );
        final source = find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              w.key.toString().contains('paper-source-'),
        );
        await tester.ensureVisible(source);
        await tester.tap(source);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Variation 1').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (_captureDir.isNotEmpty) {
          await tester.ensureVisible(find.text('Link to subject unit'));
          await tester.pumpAndSettle();
          await _capture(
            tester,
            'unit-link-${size.width.toInt()}-${brightness.name}',
          );
          await tester.ensureVisible(find.text('Session controls'));
          await tester.pumpAndSettle();
          await _capture(
            tester,
            'merged-actions-${size.width.toInt()}-${brightness.name}',
          );
        }
        await _tap(tester, 'Exams');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manage-paper-EXAM')).hitTestable(),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('manage-paper-EXAM')));
        await tester.pumpAndSettle();
        expect(find.byType(StandalonePaperLibraryScreen), findsOneWidget);
        await _capture(
          tester,
          'editor-${size.width.toInt()}-${brightness.name}',
        );
        for (final text in [
          'Populate objective',
          'Populate theory',
          'Populate essay',
          'Save Exam draft',
          'Teacher copy',
          'Student copy',
          'Exam title',
          'Option A',
          'Learn First',
        ]) {
          final finder = find.text(text).first;
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Option A').first);
        await _capture(
          tester,
          'editor-question-${size.width.toInt()}-${brightness.name}',
        );
        for (final mode in ['Teacher copy', 'Student copy']) {
          await _tap(tester, mode);
          await tester.ensureVisible(find.widgetWithText(ChoiceChip, mode));
          await tester.pumpAndSettle();
          await _capture(
            tester,
            'review-${mode.split(' ').first.toLowerCase()}-${size.width.toInt()}-${brightness.name}',
          );
          expect(tester.takeException(), isNull);
        }

        await tester.ensureVisible(
          find.byKey(const ValueKey('preview-paper-EXAM')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('preview-paper-EXAM')));
        await tester.pumpAndSettle();
        await _capture(
          tester,
          'preview-${size.width.toInt()}-${brightness.name}',
        );
        await tester.scrollUntilVisible(
          find.text('Answer & marking notes').first,
          200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(find.text('Correct answer: A) Order from home'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
