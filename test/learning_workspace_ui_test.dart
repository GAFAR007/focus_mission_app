/**
 * WHAT: Exercises real learning screens and captures reviewable UI evidence.
 * WHY: Restart, delayed assessment feedback, saved writing and responsive
 * teacher controls must survive the shared design change.
 * HOW: Inject offline API fixtures into production widgets; optionally write
 * PNGs with --dart-define=FOCUS_UI_CAPTURE_DIR=/absolute/path.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/mission_play_screen.dart';
import 'package:focus_mission_app/features/teacher/presentation/mission_builder_sheet.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _student = AuthSession(
  token: 'fixture-token',
  user: AppUser(id: 'student', name: 'Student fixture', role: 'student'),
);
const _captureDir = String.fromEnvironment('FOCUS_UI_CAPTURE_DIR');
final _captureKey = GlobalKey();

class _ApiFixture {
  final completed = <Map<String, dynamic>>[];
  bool finalDraft = false;
  int failedCompletions = 0;
  late final api = FocusMissionApi(
    client: MockClient((request) async {
      Map<String, dynamic> response = {};
      if (request.url.path.endsWith('/session/complete')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        completed.add(body);
        if (failedCompletions > 0) {
          failedCompletions--;
          return http.Response(jsonEncode({'message': 'Offline fixture'}), 503);
        }
        final answers = (body['resultEvidence']['questionResponses'] as List);
        final correct = answers.where((a) => a['selectedIndex'] == 0).length;
        final total = body['missionId'] == 'Q5 Daily'
            ? 5
            : body['missionId'] == 'Q8 Revision'
            ? 8
            : 10;
        response = {
          'student': {'id': 'student', 'name': 'Student fixture'},
          if (correct < 7 || total == 8 || total == 5) ...{
            'retryRequired': true,
            'correctAnswers': correct,
            'totalQuestions': total,
            'requiredCorrect': total == 10 ? 7 : total,
          },
          if (correct >= 7 && total == 10) ...{
            'resultPackageId': 'result-fixture',
            'sessionLog': {'xpAwarded': 35},
          },
        };
      } else if (request.url.path.endsWith('/work-draft')) {
        response = {
          'workDraft': finalDraft
              ? {
                  'missionId': 'essay',
                  'missionType': 'ESSAY_BUILDER',
                  'status': 'in_progress',
                  'version': 1,
                  'essayBuilder': {
                    'selectedAnswers': [
                      {
                        'sentenceId': 's1',
                        'blankId': 'b1',
                        'selectedOption': 'A',
                      },
                    ],
                    'currentSentenceIndex': 1,
                    'finalEssayText':
                        'My independently written final answer stays separate from the guided example.',
                  },
                }
              : null,
        };
      } else if (request.url.path.endsWith('/essay-context')) {
        response = {
          'essayContext': {
            'learningOutcomes': [
              {
                'taskCode': 'P1',
                'text': 'Explain how an online business meets customer needs.',
                'available': true,
              },
            ],
          },
        };
      } else {
        response = {
          'certifications': [],
          'files': [],
          'references': [],
          'editable': true,
        };
      }
      return http.Response(
        jsonEncode(response),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
}

StartedMission _mission(
  String kind, {
  bool learning = false,
}) => StartedMission.fromJson({
  'studentId': 'student',
  'subjectId': 'subject',
  'sessionType': 'morning',
  'startedAt': '2026-12-06T09:00:00Z',
  'mission': {
    'id': kind,
    'title': kind == 'theory'
        ? 'P1 Theory'
        : kind == 'essay'
        ? 'P1 Essay Builder'
        : kind,
    'draftFormat': kind == 'theory'
        ? 'THEORY'
        : kind == 'essay'
        ? 'ESSAY_BUILDER'
        : 'QUESTIONS',
    'status': 'published',
    'sessionType': 'morning',
    'subject': {'id': 'subject', 'name': 'Business'},
    'taskCodes': ['P1'],
    'teacherNote': 'Take your time. Read each question carefully.',
    'questionCount': kind == 'Q5 Daily'
        ? 5
        : kind == 'Q8 Revision'
        ? 8
        : kind == 'theory'
        ? 2
        : 10,
    'questions': List.generate(
      kind == 'Q5 Daily'
          ? 5
          : kind == 'Q8 Revision'
          ? 8
          : kind == 'theory'
          ? 2
          : 10,
      (i) => {
        'id': 'q$i',
        'prompt': kind == 'theory'
            ? 'Explain how an online business helps its customers.'
            : 'Question ${i + 1}: How can an online shop help its customers?',
        'learningText': learning
            ? 'What is it?\nAn online shop sells products over the internet.\nWhat does it do?\nIt lets customers compare products and place orders.\nWhy do I need it?\nCustomers can shop without travelling to a store.\nHow do I use it?\nChoose a product, check the details and place an order.\nWhere does it go?\nThe order is sent securely to the business.\nHow do I check it?\nRead the order confirmation and check the delivery details.'
            : '',
        'options': [
          'Order products from home',
          'Close the website',
          'Hide product details',
          'Remove all delivery choices',
        ],
        'correctIndex': 0,
        'explanation': 'Customers can order from home using an online shop.',
        'answerMode': kind == 'theory' ? 'short_answer' : 'multiple_choice',
        'minWordCount': 12,
      },
    ),
    if (kind == 'essay')
      'draftJson': {
        'type': 'ESSAY_BUILDER',
        'mode': 'NORMAL',
        'targets': {
          'targetWordMin': 100,
          'targetWordMax': 500,
          'targetSentenceCount': 1,
          'targetBlankCount': 1,
        },
        'sentences': [
          {
            'id': 's1',
            'role': 'Introduction',
            'learnFirst': {
              'title': 'Learn First',
              'bullets': [
                'An online shop sells over the internet.',
                'Explain a benefit for customers.',
                'Use your own words in your final answer.',
              ],
            },
            'parts': [
              {
                'type': 'text',
                'value':
                    'An online shop helps customers find useful products without travelling to a physical store. Clear descriptions and pictures let people compare the available choices before they buy. Customers can check the price, read delivery information and choose an item that meets their needs. Secure payment helps them place an order confidently. The business can send an order confirmation and provide a tracking link so the customer knows when the parcel should arrive. If something goes wrong, a clear contact page helps the customer request support. These features can make shopping convenient and encourage customers to return in the future. Online shops help customers to ',
              },
              {
                'type': 'blank',
                'blankId': 'b1',
                'options': {
                  'A': 'order from home.',
                  'B': 'hide products.',
                  'C': 'close shops.',
                  'D': 'remove choices.',
                },
                'correctOption': 'A',
              },
            ],
          },
        ],
      },
  },
});

Future<void> _setup(
  WidgetTester tester,
  Size size,
  Brightness brightness,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

Future<void> _open(
  WidgetTester tester,
  String kind,
  _ApiFixture fixture, {
  bool learning = false,
  double scale = 1,
}) async {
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
        home: MissionPlayScreen(
          session: _student,
          startedMission: _mission(kind, learning: learning),
          api: fixture.api,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.testTextInput.hide();
  await tester.pumpAndSettle();
  final finder = find.text(label).first;
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  await tester.pumpAndSettle();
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

class _ReferenceTestBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => _captureDir.isEmpty;
}

void main() {
  _ReferenceTestBinding();
  setUp(() {
    WidgetController.hitTestWarningShouldBeFatal = true;
    const channels = [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers/events',
    ];
    for (final channel in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), (_) async => 1);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('xyz.luan/audioplayers'),
          (call) async {
            if (call.method == 'create') {
              final playerId = (call.arguments as Map)['playerId'];
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                  .setMockMethodCallHandler(
                    MethodChannel('xyz.luan/audioplayers/events/$playerId'),
                    (_) async => null,
                  );
            }
            return 1;
          },
        );
  });
  setUpAll(() async {
    final loader = FontLoader('Inter');
    for (final weight in [400, 600, 700, 800, 900]) {
      loader.addFont(rootBundle.load('assets/Inter-$weight.ttf'));
    }
    await loader.load();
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
  for (final brightness in Brightness.values) {
    for (final size in [const Size(1512, 982), const Size(420, 900)]) {
      testWidgets(
        'essay switches preserve writing and saved choices ${brightness.name} ${size.width}',
        (tester) async {
          await _setup(tester, size, brightness);
          final fixture = _ApiFixture()..finalDraft = true;
          await _open(tester, 'essay', fixture);
          final editor = find.byType(TextField).last;
          const writing =
              'My own final essay is still here after reviewing the multiple choice.';
          await tester.ensureVisible(editor);
          await tester.enterText(editor, writing);
          await _tap(tester, 'Multiple choice');
          expect(find.text('Your final essay'), findsNothing);
          expect(find.text('Review saved choices'), findsOneWidget);
          expect(find.text('Continue to final essay'), findsOneWidget);
          await _capture(
            tester,
            'essay-switch-${size.width.toInt()}-${brightness.name}',
          );
          await _tap(tester, 'Review saved choices');
          await _tap(tester, 'hide products.');
          // WHY: Viewing completed choices cannot invalidate guided evidence.
          expect(
            find.text('1 of 1 guided sentences completed'),
            findsOneWidget,
          );
          await _tap(tester, 'Final essay');
          expect(find.text(writing), findsOneWidget);
          expect(find.text('Review & Write Your Final Essay'), findsOneWidget);
          await _tap(tester, 'Multiple choice');
          await _tap(tester, 'Continue to final essay');
          expect(find.text(writing), findsOneWidget);
          expect(fixture.completed, isEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
    testWidgets(
      'final essay stays gated until guided completion ${brightness.name}',
      (tester) async {
        await _setup(tester, const Size(420, 900), brightness);
        final fixture = _ApiFixture();
        await _open(tester, 'essay', fixture);
        final tab = tester.widget<ChoiceChip>(
          find.byKey(const Key('essay_final_tab')),
        );
        expect(tab.onSelected, isNull);
        expect(find.text('Your final essay'), findsNothing);
        await _tap(tester, 'order from home.');
        expect(find.text('Your final essay'), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const Key('essay_final_tab')))
              .onSelected,
          isNotNull,
        );
        await _tap(tester, 'Multiple choice');
        expect(find.text('Review saved choices'), findsOneWidget);
        expect(fixture.completed, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
  for (final count in [5, 8]) {
    testWidgets('Q$count wrong late answer records attempt then restarts Q1', (
      tester,
    ) async {
      await _setup(tester, const Size(420, 900), Brightness.light);
      final fixture = _ApiFixture();
      await _open(tester, count == 5 ? 'Q5 Daily' : 'Q8 Revision', fixture);
      final wrongAt = count == 5 ? 2 : 7;
      for (var i = 0; i < wrongAt; i++) {
        await _tap(tester, 'Order products from home');
        await _tap(tester, 'Next Question');
      }
      await _tap(tester, 'Close the website');
      expect(fixture.completed, hasLength(1));
      expect(
        fixture.completed.single['resultEvidence']['questionResponses'],
        hasLength(wrongAt + 1),
      );
      expect(find.text('Restart from Question 1'), findsOneWidget);
      await _capture(tester, 'q$count-restart-mobile-light');
      await _tap(tester, 'Restart from Question 1');
      expect(find.text('Question 1 of $count'), findsOneWidget);
      expect(find.text('Choose an Answer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('retry save failure keeps answers until the audit is saved', (
    tester,
  ) async {
    await _setup(tester, const Size(420, 900), Brightness.light);
    final fixture = _ApiFixture()..failedCompletions = 1;
    await _open(tester, 'Q5 Daily', fixture);
    await _tap(tester, 'Close the website');
    expect(find.text('Save attempt and restart'), findsOneWidget);
    expect(find.text('Question 1 of 5'), findsOneWidget);
    await _tap(tester, 'Order products from home');
    expect(fixture.completed, hasLength(1));
    await _tap(tester, 'Save attempt and restart');
    expect(fixture.completed, hasLength(2));
    expect(
      fixture.completed[0]['resultEvidence']['questionResponses'],
      fixture.completed[1]['resultEvidence']['questionResponses'],
    );
    expect(find.text('Choose an Answer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final correct in [6, 7]) {
    testWidgets(
      'assessment $correct of 10 reveals result only after final submit',
      (tester) async {
        await _setup(tester, const Size(1440, 1050), Brightness.light);
        final fixture = _ApiFixture();
        await _open(tester, 'Assessment A', fixture);
        for (var i = 0; i < 10; i++) {
          await _tap(
            tester,
            i < correct ? 'Order products from home' : 'Close the website',
          );
          expect(fixture.completed, isEmpty);
          expect(find.text('Nice work'), findsNothing);
          expect(
            find.text('Customers can order from home using an online shop.'),
            findsNothing,
          );
          if (i < 9) await _tap(tester, 'Next Question');
        }
        await _tap(tester, 'Finish Mission');
        expect(fixture.completed, hasLength(1));
        expect(
          fixture.completed.single['resultEvidence']['questionResponses'],
          hasLength(10),
        );
        expect(
          find.text(
            correct == 6 ? 'Retry Full Assessment' : 'Assessment passed',
          ),
          findsOneWidget,
        );
        await _capture(tester, 'assessment-${correct * 10}-desktop-light');
        for (final appearance in Brightness.values) {
          tester.platformDispatcher.platformBrightnessTestValue = appearance;
          tester.view.physicalSize = const Size(420, 900);
          await tester.pumpAndSettle();
          await _capture(
            tester,
            'assessment-${correct * 10}-mobile-${appearance.name}',
          );
        }
        tester.view.physicalSize = const Size(1440, 1050);
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        await tester.pumpAndSettle();
        if (correct == 6) {
          await _tap(tester, 'Retry Full Assessment');
          expect(find.text('Question 1 of 10'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final appearance in Brightness.values) {
    for (final viewport in ['desktop', 'mobile']) {
      final size = viewport == 'desktop'
          ? const Size(1512, 982)
          : const Size(420, 900);
      for (final kind in [
        'Q5 Daily',
        'Q8 Revision',
        'Assessment A',
        'Assessment B',
        'theory',
        'essay',
        'final essay',
      ]) {
        testWidgets('$kind $viewport ${appearance.name} preserves controls', (
          tester,
        ) async {
          await _setup(tester, size, appearance);
          final fixture = _ApiFixture()..finalDraft = kind == 'final essay';
          await _open(
            tester,
            kind == 'final essay' ? 'essay' : kind,
            fixture,
            learning: kind == 'theory' || kind.startsWith('Q'),
          );
          final name =
              '${kind.toLowerCase().replaceAll(' ', '-')}-$viewport-${appearance.name}';
          if (kind == 'essay') {
            final sentenceHeading = tester.widget<Text>(
              find.textContaining('Sentence 1 ·').first,
            );
            expect(sentenceHeading.style?.fontFamily, 'Inter');
            final sentencePreviews = tester.widgetList<RichText>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is RichText &&
                    widget.text.toPlainText().startsWith(
                      'An online shop helps',
                    ),
              ),
            );
            expect(sentencePreviews, isNotEmpty);
            for (final preview in sentencePreviews) {
              expect(preview.text.style?.fontFamily, 'Inter');
            }
          }
          await _capture(tester, name);
          if (kind == 'final essay') {
            expect(
              find.text(
                'My independently written final answer stays separate from the guided example.',
              ),
              findsOneWidget,
            );
            await tester.ensureVisible(find.byType(TextField).last);
            await _capture(tester, '$name-editor');
          }
          if (kind == 'theory' || kind.startsWith('Q')) {
            if (find.text('Continue to Question').evaluate().isNotEmpty) {
              await _tap(tester, 'Continue to Question');
              await _capture(tester, '$name-question');
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
      for (final textScale in [1.0, if (viewport == 'mobile') 2.0]) {
        testWidgets(
          'teacher review $viewport ${appearance.name} text $textScale retains actions and question edits',
          (tester) async {
            await _setup(
              tester,
              textScale == 2 ? const Size(320, 900) : size,
              appearance,
            );
            final fixture = _ApiFixture();
            await tester.pumpWidget(
              RepaintBoundary(
                key: _captureKey,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(textScale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => showMissionBuilderSheet(
                          context,
                          session: const AuthSession(
                            token: 'teacher-token',
                            user: AppUser(
                              id: 'teacher',
                              name: 'Teacher',
                              role: 'teacher',
                            ),
                          ),
                          student: const StudentSummary(
                            id: 'student',
                            name: 'Student fixture',
                            xp: 0,
                            streak: 0,
                          ),
                          subject: const SubjectSummary(
                            id: 'subject',
                            name: 'Business',
                          ),
                          sessionType: 'morning',
                          targetDate: DateTime.now(),
                          api: fixture.api,
                          initialDraft: _mission(
                            'Q5 Daily',
                            learning: true,
                          ).mission.copyWith(status: 'draft'),
                        ),
                        child: const Text('Open draft'),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await _tap(tester, 'Open draft');
            for (final label in [
              'Back',
              'Review Draft',
              'Draft only',
              'Change mission date',
              'Populate objective',
              'Populate theory',
              'Populate essay',
              'Regenerate with Groq',
              'Save Draft',
              'Publish Mission',
              'Download Teacher Copy',
              'Download Student Copy',
              'Teacher evidence for question 1',
            ]) {
              expect(find.text(label), findsWidgets, reason: label);
            }
            await _capture(
              tester,
              'teacher-$viewport-${appearance.name}${textScale == 2 ? '-text200' : ''}',
            );
            final field = find.byWidgetPredicate(
              (w) =>
                  w is TextField &&
                  w.controller?.text ==
                      _mission('Q5 Daily').mission.questions.first.prompt,
            );
            await tester.ensureVisible(field.first);
            await tester.enterText(field.first, 'My unsaved wording');
            await _tap(tester, 'Q2');
            await _tap(tester, 'Q1');
            expect(find.text('My unsaved wording'), findsOneWidget);
            await _capture(
              tester,
              'teacher-$viewport-${appearance.name}${textScale == 2 ? '-text200' : ''}-editor',
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
  testWidgets('320px and 200 percent text keeps student actions reachable', (
    tester,
  ) async {
    await _setup(tester, const Size(320, 900), Brightness.dark);
    await _open(tester, 'Q5 Daily', _ApiFixture(), scale: 2);
    await tester.ensureVisible(find.text('Choose an Answer'));
    expect(tester.takeException(), isNull);
    await _capture(tester, 'q5-320-dark-text200');
  });
}
