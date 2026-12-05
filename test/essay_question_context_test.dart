/**
 * WHAT: Exercises the shared essay LO question and teacher learning link.
 * WHY: Students must see the correct criterion before writing without losing
 * draft text, and teacher links must survive the existing save/reopen flow.
 * HOW: Use actual screens with mocked HTTP, including failures and code changes.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/theme/app_theme.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/mission_play_screen.dart';
import 'package:focus_mission_app/features/teacher/presentation/mission_builder_sheet.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/widgets/essay_question_panel.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _lo =
    'Explain why security and protecting customer information are important when a business goes online.';
const _student = AuthSession(
  token: 'student-token',
  user: AppUser(id: 'student-1', name: 'Student One', role: 'student'),
);
const _teacher = AuthSession(
  token: 'teacher-token',
  user: AppUser(id: 'teacher-1', name: 'Teacher One', role: 'teacher'),
);

Map<String, dynamic> _mission({String link = ''}) => {
  'id': 'mission-essay',
  'title': 'Business online',
  'teacherNote': 'Read carefully.',
  'sourceUnitText':
      'Businesses protect names, addresses and payment information with suitable security. This helps customers trust an online business.',
  'draftFormat': 'ESSAY_BUILDER',
  'status': 'published',
  'sessionType': 'morning',
  'availableOnDate': '2099-01-01',
  'taskCodes': ['P1'],
  'questionCount': 1,
  'subject': {'id': 'subject-1', 'name': 'DSA'},
  'questions': [],
  'draftJson': {
    'mode': 'NORMAL',
    'type': 'ESSAY_BUILDER',
    'learningResourceUrl': link,
    'targets': {
      'targetWordMin': 100,
      'targetWordMax': 500,
      'targetSentenceCount': 1,
      'targetBlankCount': 1,
    },
    'sentences': [
      {
        'id': 's1',
        'role': 'topic',
        'learnFirst': {
          'title': 'Learn first',
          'bullets': [
            'Protect personal information.',
            'Use suitable security.',
            'Build customer trust.',
          ],
        },
        'parts': [
          {'type': 'text', 'value': 'Online sales are '},
          {
            'type': 'blank',
            'blankId': 'b1',
            'options': {
              'A': 'useful.',
              'B': 'silent.',
              'C': 'paper.',
              'D': 'closed.',
            },
            'correctOption': 'A',
          },
        ],
      },
    ],
  },
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);
Map<String, dynamic> _context({
  String code = 'P1',
  String text = _lo,
  String link = 'https://example.test/security',
}) => {
  'essayContext': {
    'learningOutcomes': [
      {'taskCode': code, 'text': text, 'available': true},
    ],
    'learningResourceUrl': link,
  },
};
StartedMission _started() => StartedMission.fromJson({
  'startedAt': '2099-01-01T09:00:00Z',
  'studentId': 'student-1',
  'subjectId': 'subject-1',
  'sessionType': 'morning',
  'maxQuestions': 1,
  'mission': _mission(),
});
Map<String, dynamic> _work({
  String text = 'My exact saved essay.',
  bool complete = true,
}) => {
  'workDraft': {
    'missionId': 'mission-essay',
    'missionType': 'ESSAY_BUILDER',
    'status': 'in_progress',
    'version': 2,
    'theoryResponses': [],
    'essayBuilder': {
      'selectedAnswers': complete
          ? [
              {'sentenceId': 's1', 'blankId': 'b1', 'selectedOption': 'A'},
            ]
          : [],
      'currentSentenceIndex': complete ? 1 : 0,
      'finalEssayText': text,
    },
  },
};

Future<void> _studentScreen(
  WidgetTester tester,
  FocusMissionApi api, {
  Key? boundary,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme.copyWith(
        textTheme: AppTheme.lightTheme.textTheme.apply(fontFamily: 'Roboto'),
      ),
      home: RepaintBoundary(
        key: boundary,
        child: MissionPlayScreen(
          session: _student,
          startedMission: _started(),
          api: api,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('only normal web learning links are actionable', () {
    expect(essayLearningUri('https://example.test/learn'), isNotNull);
    expect(essayLearningUri(' http://example.test/learn '), isNotNull);
    for (final value in [
      '',
      'javascript:alert(1)',
      'data:text/html,x',
      'file:///tmp/x',
      'https://name:secret@example.test',
      'lesson',
      'https://example.test/${'a' * 2048}',
    ]) {
      expect(essayLearningUri(value), isNull);
    }
  });

  testWidgets(
    'LO and link precede guided writing without bypassing the essay gates',
    (tester) async {
      final paths = <String>[];
      final api = FocusMissionApi(
        client: MockClient((request) async {
          paths.add(request.url.path);
          return request.url.path.endsWith('essay-context')
              ? _json(_context())
              : _json(_work(text: '', complete: false));
        }),
      );
      await _studentScreen(tester, api);
      final question = find.text('P1 · $_lo');
      expect(question, findsOneWidget);
      expect(tester.widget<Text>(question).style?.fontWeight, FontWeight.w800);
      expect(find.text('Open teacher learning link'), findsOneWidget);
      expect(
        tester.getTopLeft(question).dy,
        lessThan(tester.getTopLeft(find.text('Learn first')).dy),
      );
      expect(find.text('Your final essay'), findsNothing);
      expect(
        paths.where((path) => path.endsWith('essay-context')),
        hasLength(1),
      );
      expect(paths.every((path) => path.contains('/student/')), isTrue);
    },
  );

  testWidgets(
    'question retry preserves editing and reopening restores exact work',
    (tester) async {
      var attempts = 0;
      var draftText = 'My exact saved essay.';
      final api = FocusMissionApi(
        client: MockClient((request) async {
          if (request.url.path.endsWith('essay-context')) {
            attempts++;
            return attempts == 1
                ? _json({'message': 'Temporary failure'}, 503)
                : _json(_context());
          }
          if (request.method == 'PUT') {
            draftText =
                (jsonDecode(request.body)['essayBuilder']['finalEssayText']
                    as String);
          }
          return _json(_work(text: draftText));
        }),
      );
      await _studentScreen(tester, api);
      expect(find.text('Retry question'), findsOneWidget);
      final field = find.byType(TextField).first;
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Edited essay survives retry and reload.');
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Retry question'));
      await tester.tap(find.text('Retry question'));
      await tester.pumpAndSettle();
      expect(find.text('P1 · $_lo'), findsOneWidget);
      expect(
        find.text('Edited essay survives retry and reload.'),
        findsOneWidget,
      );
      expect(find.text('Your final essay'), findsOneWidget);
      expect(
        find.text('Write an essay based on your above understanding'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await _studentScreen(tester, api);
      expect(
        find.text('Edited essay survives retry and reload.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'changed criteria discard stale LO responses and missing LO is explicit',
    (tester) async {
      final first = Completer<http.Response>();
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(request.url.path, contains('/teacher/'));
          return request.url.queryParameters['taskCodes'] == 'P1'
              ? first.future
              : _json({
                  'essayContext': {
                    'learningOutcomes': [
                      {'taskCode': 'M2', 'text': '', 'available': false},
                    ],
                    'learningResourceUrl': 'javascript:alert(1)',
                  },
                });
        }),
      );
      Widget panel(String code) => MaterialApp(
        home: Scaffold(
          body: EssayQuestionPanel(
            api: api,
            token: 'teacher-token',
            missionId: 'mission-essay',
            taskCodes: [code],
            asTeacher: true,
          ),
        ),
      );
      await tester.pumpWidget(panel('P1'));
      await tester.pumpWidget(panel('M2'));
      await tester.pumpAndSettle();
      expect(
        find.text('M2 · Learning objective not supplied yet.'),
        findsOneWidget,
      );
      first.complete(_json(_context()));
      await tester.pumpAndSettle();
      expect(find.text('P1 · $_lo'), findsNothing);
      expect(find.text('Open teacher learning link'), findsNothing);
    },
  );

  testWidgets(
    'teacher saves, reopens and removes a learning link without replacing essay content',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var savedMission = _mission();
      Map<String, dynamic>? savedBody;
      final api = FocusMissionApi(
        client: MockClient((request) async {
          if (request.url.path.endsWith('essay-context')) {
            return _json(_context());
          }
          if (request.method == 'PATCH') {
            savedBody = jsonDecode(request.body) as Map<String, dynamic>;
            savedMission = {...savedMission, ...savedBody!};
            return _json({'mission': savedMission});
          }
          return _json({'certifications': []});
        }),
      );
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showMissionBuilderSheet(
                    context,
                    session: _teacher,
                    student: const StudentSummary(
                      id: 'student-1',
                      name: 'Student One',
                      xp: 0,
                      streak: 0,
                    ),
                    subject: const SubjectSummary(id: 'subject-1', name: 'DSA'),
                    sessionType: 'morning',
                    targetDate: DateTime(2099),
                    api: api,
                    initialDraft: MissionPayload.fromJson(savedMission),
                  ),
                  child: const Text('Open essay'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open essay'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text('P1 · $_lo'), findsOneWidget);
      final linkField = find.byKey(const ValueKey('essay-learning-link'));
      await tester.ensureVisible(linkField);
      await tester.enterText(linkField, 'javascript:alert(1)');
      await tester.ensureVisible(find.text('Save Changes').first);
      await tester.tap(find.text('Save Changes').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Use a full http or https learning link.'),
        findsOneWidget,
      );
      expect(savedBody, isNull);
      await tester.ensureVisible(linkField);
      await tester.enterText(linkField, 'https://example.test/teacher-guide');
      await tester.pumpAndSettle();
      final save = find.text('Save Changes').first;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(savedBody, isNotNull);
      final draft = savedBody!['draftJson'] as Map<String, dynamic>;
      expect(
        draft['learningResourceUrl'],
        'https://example.test/teacher-guide',
      );
      expect(draft['sentences'], (_mission()['draftJson'] as Map)['sentences']);
      await tester.pumpWidget(const SizedBox());
      await open();
      expect(
        tester.widget<TextFormField>(linkField).controller?.text,
        'https://example.test/teacher-guide',
      );
      await tester.ensureVisible(linkField);
      await tester.enterText(linkField, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Changes').first);
      await tester.tap(find.text('Save Changes').first);
      await tester.pumpAndSettle();
      expect((savedBody!['draftJson'] as Map)['learningResourceUrl'], '');
    },
  );

  for (final size in [const Size(390, 844), const Size(1440, 1100)]) {
    testWidgets('essay question and link fit ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final output = Platform.environment['ESSAY_UI_OUTPUT'];
      if (output != null) {
        await tester.runAsync(() async {
          final loader = FontLoader('Roboto');
          for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
            final bytes = await File(
              '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
            ).readAsBytes();
            loader.addFont(Future.value(ByteData.sublistView(bytes)));
          }
          await loader.load();
          final icons = FontLoader('MaterialIcons');
          final bytes = await File(
            '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytes();
          icons.addFont(Future.value(ByteData.sublistView(bytes)));
          await icons.load();
        });
      }
      final api = FocusMissionApi(
        client: MockClient(
          (request) async => request.url.path.endsWith('essay-context')
              ? _json(_context())
              : _json(_work(text: '', complete: false)),
        ),
      );
      final key = GlobalKey();
      await _studentScreen(tester, api, boundary: key);
      expect(find.text('P1 · $_lo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (output != null) {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$output/essay-${size.width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
