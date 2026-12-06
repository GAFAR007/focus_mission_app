/**
 * WHAT: Blocks clipboard paste in student answers while preserving copying.
 * WHY: Students write theory and final essay answers themselves, but must be
 * able to select, copy, edit and restore their own saved work normally.
 * HOW: Wrap only answer fields in an overridable PasteTextIntent action and
 * focused browser guard. The field uses selectionControls below to omit paste
 * from its toolbar and accessibility actions while keeping copy and selection.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'student_answer_paste_guard_stub.dart'
    if (dart.library.js_interop) 'student_answer_paste_guard_web.dart';

class StudentAnswerInput extends StatefulWidget {
  const StudentAnswerInput({super.key, required this.child});

  final Widget child;
  static final TextSelectionControls selectionControls =
      _StudentAnswerSelectionControls();

  @override
  State<StudentAnswerInput> createState() => _StudentAnswerInputState();
}

class _StudentAnswerInputState extends State<StudentAnswerInput> {
  final _focusNode = FocusNode(debugLabel: 'Student written answer');
  late final void Function() _removeBrowserGuard;

  @override
  void initState() {
    super.initState();
    _removeBrowserGuard = installStudentAnswerPasteGuard(
      () => _focusNode.hasFocus,
    );
  }

  @override
  void dispose() {
    _removeBrowserGuard();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focusNode,
    canRequestFocus: false,
    child: Actions(
      actions: <Type, Action<Intent>>{
        // WHY: Consume paste intents, including native desktop menu selectors,
        // without disabling copy, selection, undo, typing or IME composition.
        PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) => null),
      },
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.keyV, control: true):
              PasteTextIntent(SelectionChangedCause.keyboard),
          SingleActivator(LogicalKeyboardKey.keyV, meta: true): PasteTextIntent(
            SelectionChangedCause.keyboard,
          ),
          SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true):
              PasteTextIntent(SelectionChangedCause.keyboard),
          SingleActivator(LogicalKeyboardKey.keyV, meta: true, shift: true):
              PasteTextIntent(SelectionChangedCause.keyboard),
          SingleActivator(LogicalKeyboardKey.insert, shift: true):
              PasteTextIntent(SelectionChangedCause.keyboard),
        },
        child: widget.child,
      ),
    ),
  );
}

class _StudentAnswerSelectionControls extends MaterialTextSelectionControls {
  // WHY: Flutter still consults this selection-control hook for accessibility
  // paste actions. Handle-only controls with a filtered menu leave that route open.
  @override
  bool canPaste(TextSelectionDelegate delegate) => false;

  @override
  Future<void> handlePaste(TextSelectionDelegate delegate) async {}
}
