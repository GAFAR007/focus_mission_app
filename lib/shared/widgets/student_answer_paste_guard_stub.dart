/**
 * WHAT: Supplies the non-browser lifecycle for student answer paste protection.
 * WHY: Native answer fields use Flutter actions and selection controls; DOM
 * listeners are installed only by the conditional browser implementation.
 * HOW: Return a no-op cleanup callback without reading clipboard contents.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

void Function() installStudentAnswerPasteGuard(bool Function() hasFocus) =>
    () {};
