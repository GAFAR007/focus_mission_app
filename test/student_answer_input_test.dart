/**
 * WHAT: Verifies paste blocking while student answer selection and copy work.
 * WHY: Clipboard restrictions must cover shortcuts, menus and accessibility
 * without breaking typing, existing saved work or unrelated teacher fields.
 * HOW: Exercise real editable widgets with a recording system clipboard.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:ui' show SemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_mission_app/shared/widgets/student_answer_input.dart';

void main() {
  late String clipboard;
  setUp(() {
    clipboard = 'Pasted content';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.getData':
              return {'text': clipboard};
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String;
              return null;
            case 'Clipboard.hasStrings':
              return {'value': clipboard.isNotEmpty};
            default:
              return null;
          }
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<TextEditingController> pumpAnswer(WidgetTester tester) async {
    final controller = TextEditingController(text: 'My saved answer');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              StudentAnswerInput(
                child: TextField(
                  key: const ValueKey('answer'),
                  controller: controller,
                  selectionControls: StudentAnswerInput.selectionControls,
                ),
              ),
              const TextField(key: ValueKey('other-field')),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('answer')));
    await tester.pumpAndSettle();
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    await tester.pump();
    return controller;
  }

  for (final shortcut in [
    'control-v',
    'meta-v',
    'control-shift-v',
    'meta-shift-v',
    'shift-insert',
  ]) {
    testWidgets('$shortcut cannot paste over a student answer', (tester) async {
      final controller = await pumpAnswer(tester);
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 15,
      );
      final modifier = shortcut.startsWith('control')
          ? LogicalKeyboardKey.controlLeft
          : shortcut.startsWith('meta')
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.shiftLeft;
      await tester.sendKeyDownEvent(modifier);
      if (shortcut.contains('-shift-')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.sendKeyEvent(
        shortcut == 'shift-insert'
            ? LogicalKeyboardKey.insert
            : LogicalKeyboardKey.keyV,
      );
      if (shortcut.contains('-shift-')) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(controller.text, 'My saved answer');
      expect(clipboard, 'Pasted content');
    });
  }

  testWidgets('copy, selection, typing and restoration remain available', (
    tester,
  ) async {
    final controller = await pumpAnswer(tester);
    await tester.enterText(
      find.byKey(const ValueKey('answer')),
      'My café answer 👩🏽‍💻',
    );
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(clipboard, 'My café answer 👩🏽‍💻');
    expect(controller.text, clipboard);
    controller.text = 'Restored saved answer';
    await tester.pump();
    expect(controller.text, 'Restored saved answer');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('answer')))
          .enableInteractiveSelection,
      isTrue,
    );
  });

  testWidgets('answer toolbar and accessibility expose copy without paste', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    final controller = await pumpAnswer(tester);
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    await tester.pumpAndSettle();
    final editableFinder = find.byType(EditableText).first;
    final node = tester.getSemantics(editableFinder);
    expect(node.getSemanticsData().hasAction(SemanticsAction.paste), isFalse);
    expect(node.getSemanticsData().hasAction(SemanticsAction.copy), isTrue);
    final editable = tester.state<EditableTextState>(editableFinder);
    editable.showToolbar();
    await tester.pumpAndSettle();
    expect(find.text('Paste'), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard, 'My saved answer');
    semantics.dispose();
  });

  testWidgets('paste intent is consumed but another field can still paste', (
    tester,
  ) async {
    final controller = await pumpAnswer(tester);
    final editable = tester.state<EditableTextState>(
      find.byType(EditableText).first,
    );
    Actions.invoke(
      editable.context,
      const PasteTextIntent(SelectionChangedCause.toolbar),
    );
    await tester.pumpAndSettle();
    expect(controller.text, 'My saved answer');
    await tester.tap(find.byKey(const ValueKey('other-field')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Pasted content'), findsOneWidget);
  });
}
