/**
 * WHAT: Immutable presentation response for the read-only learning helper.
 * WHY: Academic decisions remain server-owned; widgets only render saved facts
 * and follow the bounded navigation returned by the authorized API.
 * HOW: Decode concise pages, contextual actions and optional progress metadata.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
class LearningHelperPage {
  LearningHelperPage(this.json);
  final Map<String, dynamic> json;
  String get title => json['title']?.toString() ?? 'Your learning helper';
  String get text => json['text']?.toString() ?? '';
  String get theme => json['theme']?.toString() ?? 'off';
  String get animationLevel => json['animationLevel']?.toString() ?? 'calm';
  bool get voiceApproved => json['voiceApproved'] == true;
  String get emotion => json['emotion']?.toString() ?? 'listening';
  Map<String, dynamic> get context =>
      Map<String, dynamic>.from(json['context'] as Map? ?? {});
  List<String> get breadcrumbs =>
      (json['breadcrumbs'] as List? ?? []).map((x) => x.toString()).toList();
  List<Map<String, dynamic>> get actions => (json['actions'] as List? ?? [])
      .whereType<Map>()
      .map((x) => Map<String, dynamic>.from(x))
      .take(4)
      .toList();
  List<Map<String, dynamic>> get metrics => (json['metrics'] as List? ?? [])
      .whereType<Map>()
      .map((x) => Map<String, dynamic>.from(x))
      .toList();
  List<Map<String, dynamic>> get items => (json['items'] as List? ?? [])
      .whereType<Map>()
      .map((x) => Map<String, dynamic>.from(x))
      .toList();
  Map<String, dynamic>? get progress => json['progress'] is Map
      ? Map<String, dynamic>.from(json['progress'] as Map)
      : null;
}
