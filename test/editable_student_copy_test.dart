/**
 * WHAT: Verifies editable student-copy downloads and their scoped API routes.
 * WHY: A student must download only the displayed result, with clear retry and
 * busy states; a teacher copy must retain the exact unit and criterion.
 * HOW: Test real binary response validation and the student report download UI.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/student/presentation/student_result_report_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

const mime =
    'application/vnd.openxmlformats-officedocument.presentationml.presentation';

class _Api extends FocusMissionApi {
  final calls = <String>[];
  Completer<List<int>> download = Completer<List<int>>();
  String type = 'THEORY';
  @override
  Future<ResultPackageData> fetchStudentResultReport({
    required String token,
    required String resultPackageId,
  }) async => ResultPackageData.fromJson({
    'id': resultPackageId,
    'studentId': 'student',
    'missionId': 'mission',
    'missionType': type,
    'meta': {
      'studentName': 'Student',
      'missionTitle': 'P1 Theory',
      'subject': 'Business',
      'taskCodes': ['P1'],
    },
    'evidence': {
      'questions': [],
      'finalEssayText': 'My exact original answer.',
    },
  });
  @override
  Future<List<int>> exportOwnStudentPowerpoint({
    required String token,
    required String resultPackageId,
  }) {
    calls.add(resultPackageId);
    return download.future;
  }
}

void main() {
  setUp(() {
    // WHY: Existing report assertions use the system reduced-motion preference.
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  tearDown(
    () => TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
        .clearAccessibilityFeaturesTestValue(),
  );
  test(
    'PowerPoint requests bind teacher unit/criterion and student result, rejecting invalid downloads',
    () async {
      final requests = <http.Request>[];
      final api = FocusMissionApi(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response.bytes(
            [0x50, 0x4b, 3, 4],
            200,
            headers: {'content-type': mime},
          );
        }),
      );
      await api.exportCriterionStudentPowerpoint(
        token: 'teacher',
        studentId: 'student',
        subjectId: 'subject',
        taskCode: 'M2',
        unitId: 'unit-12',
      );
      expect(
        requests.last.url.path,
        '/api/teacher/students/student/subjects/subject/task-focus/M2/student-copy.pptx',
      );
      expect(requests.last.url.queryParameters['unitId'], 'unit-12');
      await api.exportOwnStudentPowerpoint(
        token: 'student-token',
        resultPackageId: 'my-result',
      );
      expect(
        requests.last.url.path,
        '/api/student/results/my-result/student-copy.pptx',
      );
      expect(requests.last.headers['Authorization'], 'Bearer student-token');
      for (final response in [
        http.Response('<html>error</html>', 200),
        http.Response.bytes(
          [0x50, 0x4b, 3, 4],
          200,
          headers: {'content-type': 'application/pdf'},
        ),
        http.Response('{"message":"Denied"}', 403),
      ]) {
        final rejected = FocusMissionApi(
          client: MockClient((_) async => response),
        );
        await expectLater(
          rejected.exportOwnStudentPowerpoint(
            token: 'token',
            resultPackageId: 'result',
          ),
          throwsA(isA<FocusMissionApiException>()),
        );
      }
    },
  );
  for (final width in [320.0, 768.0]) {
    testWidgets(
      'student copy fits $width and retries without changing the result',
      (tester) async {
        final api = _Api();
        await tester.binding.setSurfaceSize(Size(width, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: StudentResultReportScreen(
              session: const AuthSession(
                token: 'token',
                user: AppUser(id: 'student', name: 'Student', role: 'student'),
              ),
              resultPackageId: 'my-result',
              api: api,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const Key('download_own_student_copy'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        expect(api.calls, ['my-result']);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        api.download.completeError(
          const FocusMissionApiException('Unavailable'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('could not download'), findsOneWidget);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
        api.download = Completer<List<int>>();
        await tester.tap(button);
        await tester.pump();
        api.download.complete([0x50, 0x4b, 3, 4]);
        await tester.pumpAndSettle();
        expect(api.calls, ['my-result', 'my-result']);
        expect(
          find.text('Open the web app to download your PowerPoint.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'objective results do not advertise an unsupported editable copy',
    (tester) async {
      final api = _Api()..type = 'QUESTIONS';
      await tester.pumpWidget(
        MaterialApp(
          home: StudentResultReportScreen(
            session: const AuthSession(
              token: 'token',
              user: AppUser(id: 'student', name: 'Student', role: 'student'),
            ),
            resultPackageId: 'my-result',
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('download_own_student_copy')), findsNothing);
    },
  );
}
