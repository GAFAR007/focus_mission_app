/**
 * WHAT: Verifies configured calendar and marked half-term download API contracts.
 * WHY: ZIP filenames must use the server's real download date and filters must
 * remain explicit rather than following the roster's latest-work sort.
 * HOW: Inspect HTTP requests and binary responses with a synthetic client.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:focus_mission_app/core/utils/focus_mission_api.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';

void main() {
  test(
    'marked ZIP sends complete scope and preserves server filename and bytes',
    () async {
      const name =
          'Grace Wesson - Unit 11 - Business Online - Autumn 1 - 2026-12-05.zip';
      var response = http.Response.bytes(
        [80, 75, 3, 4, 0, 255],
        200,
        headers: {
          'content-type': 'application/zip',
          'content-disposition':
              "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}",
        },
      );
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/teacher/students/student/marked-task-focus-work.zip',
          );
          expect(request.url.queryParameters, {
            'unitId': 'unit',
            'academicYear': '2026-2027',
            'halfTerm': 'Autumn 1',
            'calendarRevision': '4',
          });
          expect(request.headers['Authorization'], 'Bearer token');
          return response;
        }),
      );
      Future<TaskFocusArchiveDownload> download() =>
          api.exportMarkedStudentWorkArchive(
            token: 'token',
            studentId: 'student',
            unitId: 'unit',
            academicYear: '2026-2027',
            halfTerm: 'Autumn 1',
            calendarRevision: 4,
          );
      final output = await download();
      expect(output.fileName, name);
      expect(output.bytes, [80, 75, 3, 4, 0, 255]);
      for (final error in [
        http.Response(
          '{"message":"No submitted and marked work for this half-term."}',
          404,
        ),
        http.Response('{"message":"School dates changed."}', 409),
      ]) {
        response = error;
        await expectLater(
          download(),
          throwsA(
            isA<FocusMissionApiException>().having(
              (e) => e.message,
              'message',
              jsonDecode(error.body)['message'],
            ),
          ),
        );
      }
      for (final invalid in [
        http.Response.bytes(
          [80, 75, 3, 4],
          200,
          headers: {'content-type': 'application/zip'},
        ),
        http.Response(
          '<html>Proxy</html>',
          200,
          headers: {'content-type': 'text/html'},
        ),
        http.Response.bytes(
          [80, 75],
          200,
          headers: {
            'content-type': 'application/zip',
            'content-disposition':
                "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}",
          },
        ),
        http.Response.bytes(
          [80, 75, 3, 4],
          200,
          headers: {
            'content-type': 'application/zip',
            'content-disposition':
                "attachment; filename*=UTF-8''..%2Funsafe.zip",
          },
        ),
      ]) {
        response = invalid;
        await expectLater(download(), throwsA(isA<FocusMissionApiException>()));
      }
    },
  );
  test(
    'calendar save includes explicit six dates and expected revision',
    () async {
      final halfTerms = [
        for (final name in [
          'Autumn 1',
          'Autumn 2',
          'Spring 1',
          'Spring 2',
          'Summer 1',
          'Summer 2',
        ])
          SchoolHalfTerm(
            name: name,
            startDate: '2026-09-01',
            endDate: '2026-10-23',
          ),
      ];
      final api = FocusMissionApi(
        client: MockClient((request) async {
          expect(request.method, 'PUT');
          expect(
            request.url.path,
            '/api/management/school-reporting-calendars/2026-2027',
          );
          expect(jsonDecode(request.body), {
            'expectedRevision': 2,
            'halfTerms': halfTerms.map((t) => t.toJson()).toList(),
          });
          return http.Response(
            jsonEncode({
              'calendars': [
                {
                  'academicYear': '2026-2027',
                  'revision': 3,
                  'halfTerms': halfTerms.map((t) => t.toJson()).toList(),
                },
              ],
            }),
            200,
          );
        }),
      );
      final calendars = await api.saveSchoolReportingCalendar(
        token: 'token',
        academicYear: '2026-2027',
        expectedRevision: 2,
        halfTerms: halfTerms,
      );
      expect(calendars.single.revision, 3);
      expect(calendars.single.halfTerms.length, 6);
    },
  );
}
