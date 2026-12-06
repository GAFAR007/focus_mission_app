/**
 * WHAT: Browser-only checks for native clipboard events in student answers.
 * WHY: Browser paste can bypass Flutter keyboard and toolbar actions.
 * HOW: Run explicitly with flutter test --platform chrome; dispatch cancelable
 * native DOM events while real answer fields gain, lose and dispose focus.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;
import 'package:focus_mission_app/shared/widgets/student_answer_input.dart';

void main() {
  testWidgets(
    'browser paste is canceled only inside a focused student answer',
    (tester) async {
      final controller = TextEditingController(text: 'My typed answer');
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
                const TextField(key: ValueKey('unrestricted')),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('answer')));
      await tester.pumpAndSettle();

      final focus = tester.widget<Focus>(
        find.byWidgetPredicate(
          (w) =>
              w is Focus && w.focusNode?.debugLabel == 'Student written answer',
        ),
      );
      expect(
        focus.focusNode!.hasFocus,
        isTrue,
        reason: 'The answer wrapper tracks descendant focus',
      );
      final paste = web.Event(
        'paste',
        web.EventInit(bubbles: true, cancelable: true),
      );
      web.document.dispatchEvent(paste);
      expect(paste.defaultPrevented, isTrue, reason: 'Native paste event');
      for (final type in ['insertFromPaste']) {
        final input = web.InputEvent(
          'beforeinput',
          web.InputEventInit(
            bubbles: true,
            cancelable: true,
            inputType: type,
            data: 'Pasted content',
          ),
        );
        web.document.dispatchEvent(input);
        expect(
          input.defaultPrevented,
          isTrue,
          reason: 'Native beforeinput $type',
        );
      }
      final copy = web.Event(
        'copy',
        web.EventInit(bubbles: true, cancelable: true),
      );
      web.document.dispatchEvent(copy);
      expect(copy.defaultPrevented, isFalse);
      final typing = web.InputEvent(
        'beforeinput',
        web.InputEventInit(
          bubbles: true,
          cancelable: true,
          inputType: 'insertText',
          data: 'é',
        ),
      );
      web.document.dispatchEvent(typing);
      expect(typing.defaultPrevented, isFalse);
      expect(controller.text, 'My typed answer');

      await tester.tap(find.byKey(const ValueKey('unrestricted')));
      await tester.pumpAndSettle();
      final outside = web.Event(
        'paste',
        web.EventInit(bubbles: true, cancelable: true),
      );
      web.document.dispatchEvent(outside);
      expect(outside.defaultPrevented, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final disposed = web.Event(
        'paste',
        web.EventInit(bubbles: true, cancelable: true),
      );
      web.document.dispatchEvent(disposed);
      expect(disposed.defaultPrevented, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
