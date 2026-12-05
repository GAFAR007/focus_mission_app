// WHAT: Verify unit-scoped reports, editable unit numbers and responsive controls.
// WHY: Identical criterion codes must never cross-fill student evidence or edits.
// HOW: Exercise the actual screen against synthetic HTTP responses in both themes.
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
import 'package:focus_mission_app/features/teacher/presentation/criterion_draft_report_screen.dart';
import 'package:focus_mission_app/shared/models/focus_mission_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'criterion_draft_report_screen_test.dart' as fixture;

Map<String, dynamic> navigation({String selected = ''}) => {
  'unitId': selected,
  'subject': {'id': 'subject-id', 'name': 'Business'},
  'units': [
    for (final n in [11, 12, 0])
      {
        'id': n == 0 ? '' : 'unit-$n',
        'title': n == 0 ? 'Unit not assigned' : 'Unit $n',
        'unitNumber': n == 0 ? null : n,
        'workCount': n == 11 ? 2 : 0,
        'criteria': [
          for (final code in n == 12 ? ['P2', 'D1'] : ['P2', 'M2', 'D1'])
            {
              'code': code,
              'group': {'P': 'Pass', 'M': 'Merit', 'D': 'Distinction'}[code[0]],
              'description': '$code official learning objective for unit $n',
            },
        ],
      },
  ],
};

Map<String, dynamic> report(String unit, String code) {
  final result = fixture.reportJson(essayComment: '$unit/$code comment');
  result['unit'] = {'id': unit, 'title': unit.replaceFirst('unit-', 'Unit ')};
  result['taskCode'] = code;
  result['criterionWording'] = '$unit/$code learning objective';
  result['hasSubmittedEvidence'] = unit == 'unit-11';
  result['essay']['finalEssayText'] = unit == 'unit-11'
      ? '$unit/$code essay'
      : '';
  result['theory']['questions'] = [];
  return result;
}

Map<String, dynamic> objectiveNavigation() {
  final data = navigation();
  data['units'][0]['criteria'] = [
    for (final code in [
      'P1',
      'P2',
      'P3',
      'P4',
      'P5',
      'P6',
      'P7',
      'M1',
      'M2',
      'M3',
      'D1',
      'D2',
    ])
      {
        'code': code,
        'group': {'P': 'Pass', 'M': 'Merit', 'D': 'Distinction'}[code[0]],
        'description': code == 'D2' ? '' : '$code saved learning objective',
        'wordingOptions': code == 'P2'
            ? ['unit-11/P2 learning objective', 'P2 alternative saved wording']
            : <String>[],
      },
  ];
  return data;
}

Map<String, dynamic> emptyReport(String unit, String code) {
  final data = report(unit, code);
  data['hasSubmittedEvidence'] = false;
  for (final section in ['q5', 'q8']) {
    data[section] = {'label': data[section]['label'], 'status': 'pending'};
  }
  data['essay'] = {
    'status': 'pending',
    'finalEssayText': '',
    'teacherComment': '',
  };
  data['theory'] = {'status': 'pending', 'questions': []};
  data['calculation'] = {
    'status': 'pending',
    'overallPercent': null,
    'securedContribution': 0,
    'rows': [],
  };
  data['criterionStatus'] = {
    'status': 'pending',
    'passed': false,
    'reason': 'No evidence submitted',
  };
  return data;
}

http.Response jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Future<void> mount(
  WidgetTester tester,
  FocusMissionApi api, {
  ThemeData? theme,
  double textScale = 1,
  GlobalKey? captureKey,
}) async {
  final base = theme ?? AppTheme.lightTheme;
  await tester.pumpWidget(
    RepaintBoundary(
      key: captureKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Platform.environment['FOCUS_REPORT_SCREENSHOTS'] == null
            ? base
            : base.copyWith(
                textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
                primaryTextTheme: base.primaryTextTheme.apply(
                  fontFamily: 'Roboto',
                ),
                inputDecorationTheme: base.inputDecorationTheme.copyWith(
                  hintStyle: base.inputDecorationTheme.hintStyle?.copyWith(
                    fontFamily: 'Roboto',
                  ),
                ),
              ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: CriterionDraftReportScreen(
          session: const AuthSession(
            token: 'fixture-token',
            user: AppUser(id: 'teacher', name: 'Teacher', role: 'teacher'),
          ),
          student: const StudentSummary(
            id: 'student',
            name: 'Fixture student',
            xp: 0,
            streak: 0,
          ),
          subjectId: 'subject-id',
          taskCode: 'P2',
          missions: const [],
          api: api,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> selectUnit(
  WidgetTester tester,
  String current,
  String title,
) async {
  final field = find.byKey(ValueKey('report_unit_$current'));
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}

String wording(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const Key('criterion_wording_field')))
    .controller!
    .text;

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  final directory = Platform.environment['FOCUS_REPORT_SCREENSHOTS'];
  if (directory == null) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File(
      '$directory/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets(
    'all P/M/D objectives and saved wording work without student evidence',
    (tester) async {
      var writes = 0;
      final api = FocusMissionApi(
        client: MockClient((request) async {
          if (request.method != 'GET') writes++;
          if (request.url.path.endsWith('/report-navigation')) {
            return jsonResponse(objectiveNavigation());
          }
          final code = request.url.path
              .split('/task-focus/')
              .last
              .split('/')
              .first;
          final data = emptyReport(
            request.url.queryParameters['unitId']!,
            code,
          );
          if (code == 'D2') {
            data['criterionWording'] = '';
            data['criterionWordingAvailable'] = false;
          }
          return jsonResponse({'report': data});
        }),
      );
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mount(tester, api);
      expect(find.text('No evidence submitted'), findsOneWidget);
      expect(wording(tester), 'unit-11/P2 learning objective');
      final savedPicker = find.ancestor(
        of: find.text('Saved learning objectives'),
        matching: find.byType(DropdownButtonFormField<String>),
      );
      await tester.ensureVisible(savedPicker);
      await tester.tap(savedPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('P2 alternative saved wording').last);
      await tester.pumpAndSettle();
      expect(wording(tester), 'P2 alternative saved wording');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report_criterion_unit-11/P2')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(
          find.byKey(const ValueKey('report_criterion_unit-11/P2')),
        ),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('report_criterion_unit-11/P2')),
      );
      await tester.pumpAndSettle();
      final menu = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: find.byKey(const ValueKey('report_criterion_unit-11/P2')),
          matching: find.byType(DropdownButton<String>),
        ),
      );
      expect(
        menu.items!.where((item) => item.enabled).map((item) => item.value),
        [
          'P1',
          'P2',
          'P3',
          'P4',
          'P5',
          'P6',
          'P7',
          'M1',
          'M2',
          'M3',
          'D1',
          'D2',
        ],
      );
      await tester.scrollUntilVisible(
        find.text('D2'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('D2').last);
      await tester.pumpAndSettle();
      expect(wording(tester), '');
      await tester.ensureVisible(
        find.text('No learning objective is saved yet.'),
      );
      expect(find.text('No learning objective is saved yet.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report_criterion_unit-11/D2')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(
          find.byKey(const ValueKey('report_criterion_unit-11/D2')),
        ),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('report_criterion_unit-11/D2')),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('P2 — P2 saved learning objective'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('P2 — P2 saved learning objective').last);
      await tester.pumpAndSettle();
      expect(wording(tester), 'P2 alternative saved wording');
      expect(writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switches exact P2/M2 scope and restores independent unsaved drafts',
    (tester) async {
      final requests = <Uri>[];
      final api = FocusMissionApi(
        client: MockClient((request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/report-navigation')) {
            return jsonResponse(navigation());
          }
          final code = request.url.path
              .split('/task-focus/')
              .last
              .split('/')
              .first;
          return jsonResponse({
            'report': report(request.url.queryParameters['unitId']!, code),
          });
        }),
      );
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mount(tester, api);
      expect(wording(tester), 'unit-11/P2 learning objective');
      await tester.enterText(
        find.byKey(const Key('criterion_wording_field')),
        'Unit 11 edited LO',
      );
      await selectUnit(tester, 'unit-11', 'Unit 12');
      expect(wording(tester), 'unit-12/P2 learning objective');
      expect(find.text('No evidence submitted'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('criterion_wording_field')),
        'Unit 12 edited LO',
      );
      await selectUnit(tester, 'unit-12', 'Unit 11');
      expect(wording(tester), 'Unit 11 edited LO');
      await tester.tap(
        find.byKey(const ValueKey('report_criterion_unit-11/P2')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pass'), findsWidgets);
      expect(find.text('Merit'), findsWidgets);
      expect(find.text('Distinction'), findsWidgets);
      await tester.tap(
        find.text('M2 — M2 official learning objective for unit 11').last,
      );
      await tester.pumpAndSettle();
      expect(wording(tester), 'unit-11/M2 learning objective');
      expect(requests.last.path, contains('/task-focus/M2/'));
      expect(requests.last.queryParameters['unitId'], 'unit-11');
      await selectUnit(tester, 'unit-11', 'Unit 12');
      expect(wording(tester), 'Unit 12 edited LO');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('save number is explicit, scoped and locked during the request', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    Map<String, dynamic>? saved;
    final api = FocusMissionApi(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/report-navigation')) {
          return jsonResponse(navigation());
        }
        if (request.url.path.endsWith('/report-units')) {
          saved = jsonDecode(request.body) as Map<String, dynamic>;
          return pending.future;
        }
        return jsonResponse({
          'report': report(request.url.queryParameters['unitId']!, 'P2'),
        });
      }),
    );
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester, api);
    await tester.tap(find.text('Save a unit number'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('report_link_unassigned')),
          )
          .value,
      false,
    );
    await tester.enterText(find.byKey(const Key('report_unit_number')), '12');
    await tester.tap(find.text('Save unit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(saved, {'unitNumber': 12, 'assignUnassigned': false});
    await tester.pump();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('report_unit_unit-11')),
          )
          .onChanged,
      isNull,
    );
    pending.complete(jsonResponse(navigation(selected: 'unit-12')));
    await tester.pumpAndSettle();
    expect(wording(tester), 'unit-12/P2 learning objective');
    expect(tester.takeException(), isNull);
  });

  testWidgets('linking cannot overwrite another unit unsaved draft', (
    tester,
  ) async {
    var writes = 0;
    final api = FocusMissionApi(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/report-navigation')) {
          return jsonResponse(navigation());
        }
        if (request.url.path.endsWith('/report-units')) {
          writes++;
        }
        return jsonResponse({
          'report': report(request.url.queryParameters['unitId']!, 'P2'),
        });
      }),
    );
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester, api);
    await tester.enterText(
      find.byKey(const Key('criterion_wording_field')),
      'Keep Unit 11 draft',
    );
    await selectUnit(tester, 'unit-11', 'Unit not assigned');
    await tester.enterText(
      find.byKey(const Key('criterion_wording_field')),
      'Keep unassigned draft',
    );
    await tester.tap(find.text('Save a unit number'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('report_link_unassigned')),
          )
          .value,
      true,
    );
    await tester.enterText(find.byKey(const Key('report_unit_number')), '11');
    await tester.tap(find.text('Save unit'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    expect(wording(tester), 'Keep unassigned draft');
    expect(find.textContaining('Your drafts are kept.'), findsOneWidget);
    await selectUnit(tester, '', 'Unit 11');
    expect(wording(tester), 'Keep Unit 11 draft');
  });

  for (final dark in [false, true]) {
    for (final narrow in [false, true]) {
      testWidgets(
        'unit controls and keyboard dialog fit ${dark ? "dark" : "light"} ${narrow ? "mobile" : "desktop"}',
        (tester) async {
          final size = narrow ? const Size(360, 800) : const Size(1440, 1050);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.binding.setSurfaceSize(size);
          if (Platform.environment['FOCUS_REPORT_SCREENSHOTS'] != null) {
            await tester.runAsync(() async {
              final text = FontLoader('Roboto');
              for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
                final bytes = await File(
                  '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
                ).readAsBytes();
                text.addFont(Future.value(ByteData.sublistView(bytes)));
              }
              await text.load();
              final icons = FontLoader('MaterialIcons');
              final bytes = await File(
                '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes();
              icons.addFont(Future.value(ByteData.sublistView(bytes)));
              await icons.load();
            });
          }
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final api = FocusMissionApi(
            client: MockClient((request) async {
              if (request.url.path.endsWith('/report-navigation')) {
                return jsonResponse(objectiveNavigation());
              }
              return jsonResponse({'report': emptyReport('unit-11', 'P2')});
            }),
          );
          final key = GlobalKey();
          final label =
              '${dark ? "dark" : "light"}-${narrow ? "mobile" : "desktop"}';
          await mount(
            tester,
            api,
            theme: dark
                ? ThemeData.dark(useMaterial3: true)
                : AppTheme.lightTheme,
            textScale: narrow ? 1.6 : 1,
            captureKey: key,
          );
          expect(tester.takeException(), isNull);
          await capture(tester, key, label);
          final picker = find.ancestor(
            of: find.text('Saved learning objectives'),
            matching: find.byType(DropdownButtonFormField<String>),
          );
          await tester.scrollUntilVisible(
            picker,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await Scrollable.ensureVisible(
            tester.element(picker),
            alignment: 0.4,
          );
          await tester.pumpAndSettle();
          await tester.tap(picker);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await capture(tester, key, '$label-objectives');
          await tester.tap(find.text('P2 alternative saved wording').last);
          await tester.pumpAndSettle();
          expect(wording(tester), 'P2 alternative saved wording');
          await tester.scrollUntilVisible(
            find.text('Save a unit number'),
            -300,
            scrollable: find.byType(Scrollable).first,
          );
          await Scrollable.ensureVisible(
            tester.element(find.text('Save a unit number')),
            alignment: 0.4,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save a unit number'));
          await tester.pumpAndSettle();
          if (narrow) {
            tester.view.viewInsets = const FakeViewPadding(bottom: 280);
            addTearDown(tester.view.resetViewInsets);
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          expect(find.text('Save unit').hitTestable(), findsOneWidget);
          await capture(tester, key, '$label-dialog');
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
