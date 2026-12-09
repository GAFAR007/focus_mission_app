/**
 * WHAT: Platform selection for the permanent learning companion viewport.
 * WHY: WebGL is optional; unsupported devices must retain all helper actions.
 * HOW: Use a local Three.js web scene and a lightweight animated native fallback.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
export 'helper_world_fallback.dart'
    if (dart.library.html) 'helper_world_web.dart';
