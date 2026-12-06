/**
 * WHAT: Reproduces written-answer races in student Tests and Exams.
 * WHY: Delayed saves and heartbeat snapshots must never replace live writing.
 * HOW: Hold synthetic API responses while typing, navigating and retrying saves.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/standalone_paper_play_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

const _student = AuthSession(
  token: 'fixture',
  user: AppUser(id: 'learner', name: 'Learner', role: 'student'),
);

class _AutosaveApi extends FocusMissionApi {
  _AutosaveApi(this.kind);
  final String kind;
  final answers = <int, String>{};
  final writes = <String>[];
  int current = 0, submits = 0, inFlight = 0, maximumInFlight = 0;
  bool rejectSaves = false;
  Completer<void>? holdSave;
  Completer<void>? holdHeartbeat;

  StartedStandalonePaperSession snapshot() =>
      StartedStandalonePaperSession.fromJson({
        'paper': {
          'id': 'paper',
          'paperKind': kind,
          'title': 'Written paper',
          'items': [
            {
              'itemIndex': 0,
              'itemType': 'THEORY',
              'prompt': 'Explain your idea.',
            },
            {
              'itemIndex': 1,
              'itemType': 'THEORY',
              'prompt': 'Write your essay.',
            },
          ],
        },
        'session': {
          'id': 'sitting',
          'status': 'active',
          'totalItems': 2,
          'currentItemIndex': current,
          'responses': List.generate(
            2,
            (index) => {
              'itemIndex': index,
              'itemType': 'THEORY',
              'textAnswer': answers[index] ?? '',
            },
          ),
        },
      });

  @override
  Future<StartedStandalonePaperSession> startStandalonePaperSession({
    required String token,
    required String studentId,
    required String paperId,
  }) async => snapshot();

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
    inFlight++;
    if (inFlight > maximumInFlight) maximumInFlight = inFlight;
    final hold = holdSave;
    holdSave = null;
    try {
      writes.add('$itemIndex:$textAnswer');
      if (rejectSaves) throw Exception('Offline fixture');
      answers[itemIndex] = (textAnswer ?? '').trim();
      current = currentItemIndex ?? current;
      final response = snapshot();
      if (hold != null) await hold.future;
      return response;
    } finally {
      inFlight--;
    }
  }

  @override
  Future<StartedStandalonePaperSession> recordStandalonePaperHeartbeat({
    required String token,
    required String studentId,
    required String sessionId,
  }) async {
    final response = snapshot();
    final hold = holdHeartbeat;
    holdHeartbeat = null;
    if (hold != null) await hold.future;
    return response;
  }

  @override
  Future<StartedStandalonePaperSession> submitStandalonePaperSession({
    required String token,
    required String studentId,
    required String sessionId,
  }) async {
    submits++;
    return snapshot();
  }
}

Future<void> _open(WidgetTester tester, _AutosaveApi api) async {
  await tester.binding.setSurfaceSize(const Size(1100, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: StandalonePaperPlayScreen(
        session: _student,
        paperId: 'paper',
        api: api,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TextEditingController _editor(WidgetTester tester) =>
    tester.widget<TextFormField>(find.byType(TextFormField)).controller!;

Future<void> _tap(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.ensureVisible(find.text(label).first);
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);
  for (final kind in ['TEST', 'EXAM']) {
    testWidgets(
      '$kind stale heartbeat cannot clear writing or change question',
      (tester) async {
        final api = _AutosaveApi(kind);
        await _open(tester, api);
        final heartbeat = Completer<void>();
        api.holdHeartbeat = heartbeat;
        await tester.pump(const Duration(seconds: 8));
        await tester.enterText(
          find.byType(TextFormField),
          'New writing before autosave',
        );
        heartbeat.complete();
        await tester.pump();
        expect(_editor(tester).text, 'New writing before autosave');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        expect(api.answers[0], 'New writing before autosave');
        // WHY: A delayed response still refers to question 1 after navigation.
        final lateHeartbeat = Completer<void>();
        api.holdHeartbeat = lateHeartbeat;
        await tester.pump(const Duration(seconds: 8));
        await _tap(tester, 'Next question');
        lateHeartbeat.complete();
        await tester.pumpAndSettle();
        expect(find.text('Write your essay.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('$kind slow autosave keeps newer text and serializes saves', (
      tester,
    ) async {
      final api = _AutosaveApi(kind);
      await _open(tester, api);
      final pending = Completer<void>();
      api.holdSave = pending;
      await tester.enterText(find.byType(TextFormField), 'First draft');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.enterText(
        find.byType(TextFormField),
        'First draft with more words ',
      );
      await tester.pump(const Duration(milliseconds: 800));
      expect(api.maximumInFlight, 1);
      pending.complete();
      await tester.pumpAndSettle();
      expect(_editor(tester).text, 'First draft with more words ');
      expect(api.answers[0], 'First draft with more words');
      expect(find.text('Saved'), findsOneWidget);
      await _tap(tester, 'Next question');
      await tester.enterText(
        find.byType(TextFormField),
        'The essay stays separate.',
      );
      await _tap(tester, 'Previous');
      expect(_editor(tester).text, 'First draft with more words ');
      expect(api.answers[1], 'The essay stays separate.');
      await tester.pumpWidget(const SizedBox());
      await _open(tester, api);
      expect(_editor(tester).text, 'First draft with more words');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$kind failed save retains text and supports retry', (
      tester,
    ) async {
      final api = _AutosaveApi(kind)..rejectSaves = true;
      await _open(tester, api);
      await tester.enterText(
        find.byType(TextFormField),
        'Keep this answer during a network problem.',
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(
        _editor(tester).text,
        'Keep this answer during a network problem.',
      );
      expect(find.text('Retry save'), findsOneWidget);
      api.rejectSaves = false;
      await _tap(tester, 'Retry save');
      expect(api.answers[0], 'Keep this answer during a network problem.');
      expect(find.text('Saved'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      '$kind heartbeat retries offline work and keeps cursor position',
      (tester) async {
        final api = _AutosaveApi(kind)..rejectSaves = true;
        await _open(tester, api);
        await tester.enterText(
          find.byType(TextFormField),
          'An answer to keep.',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        final controller = _editor(tester);
        controller.selection = const TextSelection.collapsed(offset: 3);
        api.rejectSaves = false;
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        expect(api.answers[0], 'An answer to keep.');
        expect(controller.selection.baseOffset, 3);
        expect(find.text('Saved'), findsOneWidget);
        // WHY: Protecting local text must still allow deliberate deletion.
        await tester.enterText(find.byType(TextFormField), '');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        expect(api.answers[0], '');
        expect(find.text('Saved'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('$kind submission also flushes an earlier unsaved question', (
      tester,
    ) async {
      final api = _AutosaveApi(kind)..rejectSaves = true;
      await _open(tester, api);
      await tester.enterText(
        find.byType(TextFormField),
        'Earlier offline theory answer.',
      );
      await _tap(tester, 'Next question');
      api.rejectSaves = false;
      await tester.enterText(
        find.byType(TextFormField),
        'A different final essay.',
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(api.answers[0], isNull);
      await _tap(tester, 'Submit ${kind == 'EXAM' ? 'Exam' : 'Test'}');
      expect(api.answers[0], 'Earlier offline theory answer.');
      expect(api.answers[1], 'A different final essay.');
      expect(find.text('Submit now'), findsOneWidget);
      await _tap(tester, 'Submit now');
      expect(api.submits, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$kind submission waits for all written answers to save', (
      tester,
    ) async {
      final api = _AutosaveApi(kind);
      await _open(tester, api);
      await _tap(tester, 'Next question');
      api.rejectSaves = true;
      await tester.enterText(
        find.byType(TextFormField),
        'The final essay must reach the server first.',
      );
      await _tap(tester, 'Submit ${kind == 'EXAM' ? 'Exam' : 'Test'}');
      expect(find.text('Submit now'), findsNothing);
      expect(api.submits, 0);
      expect(
        _editor(tester).text,
        'The final essay must reach the server first.',
      );
      api.rejectSaves = false;
      await _tap(tester, 'Retry save');
      await _tap(tester, 'Submit ${kind == 'EXAM' ? 'Exam' : 'Test'}');
      expect(find.text('Submit now'), findsOneWidget);
      await _tap(tester, 'Keep working');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
