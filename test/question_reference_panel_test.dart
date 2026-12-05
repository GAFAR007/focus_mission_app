/**
 * WHAT: Verifies the shared learner/teacher reference editor and API contract.
 * WHY: Optional references must save per question, stay read only after submit,
 * and keep rejected saves visible instead of silently losing entered sources.
 * HOW: Exercise the actual widget with an injectable API and real validation.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:focus_mission_app/shared/widgets/question_reference_panel.dart';

class _Api extends FocusMissionApi {
  bool editable = true;
  bool reject = false;
  final List<QuestionReferenceData> refs = [];
  final List<String> calls = [];
  QuestionReferencesData get data =>
      QuestionReferencesData(references: List.of(refs), editable: editable);
  @override
  Future<QuestionReferencesData> fetchQuestionReferences({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
  }) async {
    calls.add('GET $missionId/$questionIndex/$asTeacher');
    return data;
  }

  @override
  Future<QuestionReferencesData> addQuestionReference({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
    required String name,
    required String url,
  }) async {
    if (reject) throw const FocusMissionApiException('Rejected');
    calls.add('POST $missionId/$questionIndex/$asTeacher');
    refs.add(
      QuestionReferenceData(
        id: 'ref',
        name: name,
        url: url,
        addedBy: 'actor',
        addedByRole: asTeacher ? 'teacher' : 'student',
      ),
    );
    return data;
  }

  @override
  Future<QuestionReferencesData> removeQuestionReference({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
    required String referenceId,
  }) async {
    calls.add('DELETE $missionId/$questionIndex/$asTeacher');
    refs.removeWhere((ref) => ref.id == referenceId);
    return data;
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Api api, {
  bool teacher = false,
  int question = 0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: QuestionReferencePanel(
          key: const ValueKey('panel'),
          api: api,
          token: 'token',
          missionId: 'mission',
          questionIndex: question,
          actorId: 'actor',
          asTeacher: teacher,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('reference URL validator permits only credential-free web links', () {
    for (final url in [
      'javascript:alert(1)',
      'file:///tmp/a',
      'https://user:password@example.org',
      'https://example.org/a b',
      'example.org',
    ]) {
      expect(referenceUri(url), isNull);
    }
    expect(referenceUri('https://example.org/source?q=1&x=2'), isNotNull);
  });
  for (final teacher in [false, true]) {
    testWidgets(
      '${teacher ? 'teacher report' : 'student question'} saves, reloads and removes named references',
      (tester) async {
        final api = _Api();
        await _pump(tester, api, teacher: teacher, question: 1);
        await tester.tap(find.text('Add reference'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'Business source',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'https://example.org/business',
        );
        await tester.tap(find.text('Save reference'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Business source'), findsOneWidget);
        expect(api.calls, contains('POST mission/1/$teacher'));
        await _pump(tester, api, teacher: teacher, question: 0);
        expect(api.calls, contains('GET mission/0/$teacher'));
        await tester.tap(find.byTooltip('Remove Business source'));
        await tester.pumpAndSettle();
        expect(api.calls, contains('DELETE mission/0/$teacher'));
        expect(find.textContaining('Business source'), findsNothing);
      },
    );
  }
  testWidgets(
    'invalid link stays in dialog; rejected save retains both fields',
    (tester) async {
      final api = _Api();
      await _pump(tester, api);
      await tester.tap(find.text('Add reference'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'My source');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'javascript:alert(1)',
      );
      await tester.tap(find.text('Save reference'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a full http or https link.'), findsOneWidget);
      expect(api.calls.where((call) => call.startsWith('POST')), isEmpty);
      api.reject = true;
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'https://example.org',
      );
      await tester.tap(find.text('Save reference'));
      await tester.pumpAndSettle();
      expect(find.text('My source'), findsOneWidget);
      expect(find.textContaining('Reference could not save'), findsOneWidget);
    },
  );
  testWidgets(
    'submitted work and another author source have no mutation controls',
    (tester) async {
      final api = _Api()..editable = false;
      api.refs.add(
        const QuestionReferenceData(
          id: 'teacher-ref',
          name: 'Teacher source',
          url: 'https://example.org',
          addedBy: 'teacher',
          addedByRole: 'teacher',
        ),
      );
      await _pump(tester, api);
      expect(find.text('Add reference'), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      api.editable = true;
      await _pump(tester, api, question: 1);
      expect(find.text('Add reference'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    },
  );
}
