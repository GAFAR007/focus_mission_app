/**
 * WHAT: Cancels native browser paste into a focused student answer field.
 * WHY: Browser Edit menus and native clipboard events can bypass Flutter's
 * keyboard actions. Other fields and copying must remain unaffected.
 * HOW: Capture paste and paste-related beforeinput events, scoped to the
 * answer field's focus, and remove both listeners when it leaves the tree.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:js_interop';
import 'package:web/web.dart' as web;

void Function() installStudentAnswerPasteGuard(bool Function() hasFocus) {
  void blockPaste(web.Event event) {
    // WHY: The guard belongs to this answer field, never the entire page.
    if (!hasFocus()) return;
    event.preventDefault();
    event.stopImmediatePropagation();
  }

  final pasteListener = blockPaste.toJS;
  final beforeInputListener = ((web.InputEvent event) {
    if (event.inputType == 'insertFromPaste' ||
        event.inputType == 'insertFromPasteAsQuotation') {
      blockPaste(event);
    }
  }).toJS;
  web.document.addEventListener('paste', pasteListener, true.toJS);
  web.document.addEventListener('beforeinput', beforeInputListener, true.toJS);
  return () {
    web.document.removeEventListener('paste', pasteListener, true.toJS);
    web.document.removeEventListener(
      'beforeinput',
      beforeInputListener,
      true.toJS,
    );
  };
}
