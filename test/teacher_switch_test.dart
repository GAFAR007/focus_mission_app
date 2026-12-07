/**
 * WHAT: Tests the temporary teacher credential card and its authenticated API.
 * WHY: Teacher access must require a password and leave student persistence intact.
 * HOW: Use controlled suggestions/login responses and synthetic HTTP fixtures.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_mission_app/core/constants/seed_credentials.dart';
import 'package:focus_mission_app/shared/models/user_role.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/features/auth/presentation/teacher_switch_sheet.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

const student = AuthSession(
  token: 'student-token',
  user: AppUser(id: 's', name: 'Learner', role: 'student'),
);
const teacher = AuthSession(
  token: 'teacher-token',
  user: AppUser(id: 't', name: 'Raz', role: 'teacher'),
);

class _Api extends FocusMissionApi {
  final searches = <String, Completer<List<DemoAccount>>>{};
  final loginResult = Completer<AuthSession>();
  String? email;
  String? password;
  @override
  Future<List<DemoAccount>> findTeacherSwitchAccounts({
    required String studentToken,
    required String query,
  }) {
    expect(studentToken, student.token);
    return searches.putIfAbsent(query, Completer<List<DemoAccount>>.new).future;
  }

  @override
  Future<AuthSession> switchToTeacher({
    required String studentToken,
    required String email,
    required String password,
  }) {
    expect(studentToken, student.token);
    this.email = email;
    this.password = password;
    return loginResult.future;
  }
}

Future<void> _open(
  WidgetTester tester,
  _Api api,
  void Function(AuthSession?) received,
) async {
  SharedPreferences.setMockInitialValues({
    'focusMission.authToken': student.token,
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => received(
              await showTeacherSwitchSheet(
                context,
                studentSession: student,
                api: api,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'prefix selection ignores stale matches, requires password and does not persist teacher',
    (tester) async {
      final api = _Api();
      AuthSession? result;
      await _open(tester, api, (value) => result = value);
      final email = find.byKey(const Key('teacher_switch_email'));
      final password = find.byKey(const Key('teacher_switch_password'));
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: email, matching: find.byType(TextField)),
            )
            .autofillHints,
        [AutofillHints.email],
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: password, matching: find.byType(TextField)),
            )
            .autofillHints,
        isNull,
      );
      await tester.enterText(email, 'r');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(email, 'raz');
      await tester.pump(const Duration(milliseconds: 300));
      api.searches['raz']!.complete([
        const DemoAccount(
          name: 'Raz Teacher',
          email: 'raz@fixture.invalid',
          role: UserRole.teacher,
        ),
      ]);
      await tester.pump();
      api.searches['r']!.complete([
        const DemoAccount(
          name: 'Old match',
          email: 'old@fixture.invalid',
          role: UserRole.teacher,
        ),
      ]);
      await tester.pump();
      expect(find.text('Old match'), findsNothing);
      await tester.tap(find.text('Raz Teacher'));
      await tester.pump();
      await tester.tap(find.text('Open teacher workspace'));
      await tester.pump();
      expect(api.email, isNull);
      await tester.enterText(password, 'synthetic-password');
      await tester.tap(find.text('Open teacher workspace'));
      await tester.pump();
      expect(api.email, 'raz@fixture.invalid');
      expect(api.password, 'synthetic-password');
      api.loginResult.complete(teacher);
      await tester.pumpAndSettle();
      expect(result, teacher);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'focusMission.authToken',
        ),
        student.token,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('closing pending sign-in discards late response safely', (
    tester,
  ) async {
    final api = _Api();
    AuthSession? result;
    await _open(tester, api, (value) => result = value);
    await tester.enterText(
      find.byKey(const Key('teacher_switch_email')),
      'raz@fixture.invalid',
    );
    await tester.enterText(
      find.byKey(const Key('teacher_switch_password')),
      'synthetic-password',
    );
    await tester.tap(find.text('Open teacher workspace'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    api.loginResult.complete(teacher);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(tester.takeException(), isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(
        'focusMission.authToken',
      ),
      student.token,
    );
  });
  testWidgets('wrong credentials clear password and retain email', (
    tester,
  ) async {
    final api = _Api();
    await _open(tester, api, (_) {});
    await tester.enterText(
      find.byKey(const Key('teacher_switch_email')),
      'raz@fixture.invalid',
    );
    await tester.enterText(
      find.byKey(const Key('teacher_switch_password')),
      'wrong-password',
    );
    await tester.tap(find.text('Open teacher workspace'));
    await tester.pump();
    api.loginResult.completeError(Exception('invalid'));
    await tester.pumpAndSettle();
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(fields.last.controller!.text, isEmpty);
    expect(fields.first.controller!.text, 'raz@fixture.invalid');
    expect(
      find.text('Check the teacher email and password, then try again.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close teacher sign-in'));
    await tester.pumpAndSettle();
  });
  test('API sends student bearer and only typed teacher credentials', () async {
    final api = FocusMissionApi(
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer student-token');
        if (request.method == 'GET') {
          expect(request.url.queryParameters['query'], 'ra+');
          expect(request.url.path, endsWith('/auth/teacher-switch/accounts'));
          return http.Response(
            jsonEncode({
              'accounts': [
                {
                  'name': 'Raz',
                  'email': 'raz@fixture.invalid',
                  'role': 'teacher',
                },
              ],
            }),
            200,
          );
        }
        expect(request.url.path, endsWith('/auth/teacher-switch/login'));
        expect(jsonDecode(request.body), {
          'email': 'raz@fixture.invalid',
          'password': 'synthetic-password',
        });
        return http.Response(
          jsonEncode({
            'token': teacher.token,
            'user': {'id': 't', 'name': 'Raz', 'role': 'teacher'},
          }),
          200,
        );
      }),
    );
    expect(
      (await api.findTeacherSwitchAccounts(
        studentToken: student.token,
        query: 'ra+',
      )).single.name,
      'Raz',
    );
    expect(
      (await api.switchToTeacher(
        studentToken: student.token,
        email: 'raz@fixture.invalid',
        password: 'synthetic-password',
      )).token,
      teacher.token,
    );
  });
}
