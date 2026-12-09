/**
 * WHAT: Exclusive presentation-only ownership of character speech.
 * WHY: The learning helper and dashboard must never talk over one another.
 * HOW: A modal acquires a lease; dashboard scenes observe it and pause voices.
 * No student record, reward, mission or progression state is changed.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/foundation.dart';

class HelperSpeechCoordinator {
  static final active = ValueNotifier<bool>(false);
  static void acquire() => active.value = true;
  static void release() => active.value = false;
}
